#!/bin/bash
# Lab 10, Phase A1c: the age each Ubuntu release ships (apt), run in that release's own container.
# Usage inside the container: /lab/runA_age3.sh <label>   (needs runA_age.sh first; LABPASS in the environment)
set -u
cd /lab; L=$1; O=out/A/age; F=$O/distro_$L.csv
V=$(age --version 2>&1)
mkdir -p /tmp/emptybin /tmp/plugbin; cp bin/plugin-v1.4.0/age-plugin-pq /tmp/plugbin/
AGE=$(command -v age)
echo "distro,age_version,test,plugin_on_path,result,message" > $F
row(){ local t=$1 p=$2 rc=$3 out=$4 ok=$5; res=fail; [ "$rc" = 0 ] && [ "$ok" = 1 ] && res=ok
  msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//'); echo "$L,$V,$t,$p,$res,\"$msg\"" >> $F; }
for p in no yes; do
  [ $p = yes ] && PTH=/tmp/plugbin || PTH=/tmp/emptybin
  for f in x25519 pq passphrase; do
    case $f in
      passphrase) out=$(env PATH=$PTH /usr/bin/python3 tools/ttyrun.py LABPASS $AGE -d -o /tmp/d.bin $O/files/$f.age 2>&1); rc=$?;;
      *) out=$(env PATH=$PTH $AGE -d -i $O/keys/$f.key -o /tmp/d.bin $O/files/$f.age 2>&1); rc=$?;;
    esac
    ok=0; cmp -s /tmp/d.bin data/backup-1MiB.bin 2>/dev/null && ok=1; row open_$f $p $rc "$out" $ok; rm -f /tmp/d.bin
  done
  out=$(env PATH=$PTH $AGE -d -i $O/plugin/pq.plugin-identity -o /tmp/d.bin $O/files/pq.age 2>&1); rc=$?
  ok=0; cmp -s /tmp/d.bin data/backup-1MiB.bin 2>/dev/null && ok=1; row open_pq_plugin_identity $p $rc "$out" $ok; rm -f /tmp/d.bin
  out=$(env PATH=$PTH $AGE -r "$(cat $O/keys/pq.pub)" -o /tmp/e.age data/backup-1MiB.bin 2>&1); rc=$?; ok=0
  [ $rc = 0 ] && bin/age-v1.4.0/age -d -i $O/keys/pq.key -o /tmp/d.bin /tmp/e.age 2>/dev/null && cmp -s /tmp/d.bin data/backup-1MiB.bin && ok=1
  row encrypt_to_pq $p $rc "$out" $ok; rm -f /tmp/e.age /tmp/d.bin
done
echo "$L done"
