#!/bin/bash
# Lab 10, Phase A1b: the age-plugin-pq route for old age versions, each Ubuntu release's own age, and speed.
# Runs inside l10-new with /lab = this folder (needs runA_age.sh first).
set -u
cd /lab
O=out/A/age; mkdir -p "$O"/plugin "$O"/timing; B=/lab/bin
mkdir -p /tmp/emptybin /tmp/plugbin; cp $B/plugin-v1.4.0/age-plugin-pq /tmp/plugbin/
PQ=$(cat "$O"/keys/pq.pub)
echo "test,age,plugin_on_path,result,message" > "$O"/plugin/plugin.csv
row(){ local t=$1 v=$2 p=$3 rc=$4 out=$5 ok=$6; res=fail; [ "$rc" = 0 ] && [ "$ok" = 1 ] && res=ok
  msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//'); echo "$t,age $v,$p,$res,\"$msg\"" >> "$O"/plugin/plugin.csv; }
# the plugin's own identity form for the post-quantum key
/tmp/plugbin/age-plugin-pq -identity -o "$O"/plugin/pq.plugin-identity "$O"/keys/pq.key
for v in v1.1.1 v1.2.1; do
  for p in no yes; do
    # /bin is a link to /usr/bin on Ubuntu, and Ubuntu 26.10 ships age-plugin-pq there, so the PATH holds only one folder
    [ $p = yes ] && PTH=/tmp/plugbin || PTH=/tmp/emptybin
    # encrypt to the post-quantum recipient, then check the file opens with age 1.4.0's own post-quantum support
    out=$(env PATH=$PTH $B/age-$v/age -r "$PQ" -o /tmp/e.age data/backup-1MiB.bin 2>&1); rc=$?; ok=0
    if [ $rc = 0 ]; then $B/age-v1.4.0/age -d -i "$O"/keys/pq.key -o /tmp/d.bin /tmp/e.age && cmp -s /tmp/d.bin data/backup-1MiB.bin && ok=1; fi
    row encrypt_to_pq $v $p $rc "$out" $ok; rm -f /tmp/e.age /tmp/d.bin
    # open the post-quantum backup made by age 1.3.2 (native identity, then the plugin identity)
    out=$(env PATH=$PTH $B/age-$v/age -d -i "$O"/keys/pq.key -o /tmp/d.bin "$O"/files/pq.age 2>&1); rc=$?; ok=0
    cmp -s /tmp/d.bin data/backup-1MiB.bin 2>/dev/null && ok=1; row open_pq_native_identity $v $p $rc "$out" $ok; rm -f /tmp/d.bin
    out=$(env PATH=$PTH $B/age-$v/age -d -i "$O"/plugin/pq.plugin-identity -o /tmp/d.bin "$O"/files/pq.age 2>&1); rc=$?; ok=0
    cmp -s /tmp/d.bin data/backup-1MiB.bin 2>/dev/null && ok=1; row open_pq_plugin_identity $v $p $rc "$out" $ok; rm -f /tmp/d.bin
  done
done
# speed: 1 GiB, age 1.4.0, three rounds each
head -c 1073741824 /dev/urandom > /tmp/big.bin
echo "mode,round,encrypt_s,decrypt_s,file_bytes" > "$O"/timing/age_1GiB.csv
for m in x25519 pq passphrase; do for r in 1 2 3; do
  case $m in
   x25519) /usr/bin/time -o /tmp/t.e -f %e $B/age-v1.4.0/age -r "$(cat "$O"/keys/x25519.pub)" -o /tmp/big.age /tmp/big.bin 2>/dev/null; e=$(tail -1 /tmp/t.e)
           /usr/bin/time -o /tmp/t.d -f %e $B/age-v1.4.0/age -d -i "$O"/keys/x25519.key -o /tmp/big.out /tmp/big.age 2>/dev/null; d=$(tail -1 /tmp/t.d);;
   pq)     e=$( { /usr/bin/time -f %e $B/age-v1.4.0/age -r "$PQ" -o /tmp/big.age /tmp/big.bin; } 2>&1 | tail -1)
           d=$( { /usr/bin/time -f %e $B/age-v1.4.0/age -d -i "$O"/keys/pq.key -o /tmp/big.out /tmp/big.age; } 2>&1 | tail -1);;
   passphrase) e=$( { /usr/bin/time -f %e python3 tools/ttyrun.py LABPASS $B/age-v1.4.0/age -p -o /tmp/big.age /tmp/big.bin >/dev/null; } 2>&1 | tail -1)
           d=$( { /usr/bin/time -f %e python3 tools/ttyrun.py LABPASS $B/age-v1.4.0/age -d -o /tmp/big.out /tmp/big.age >/dev/null; } 2>&1 | tail -1);;
  esac
  cmp -s /tmp/big.bin /tmp/big.out || e="$e(MISMATCH)"
  echo "$m,$r,$e,$d,$(stat -c %s /tmp/big.age)" >> "$O"/timing/age_1GiB.csv; rm -f /tmp/big.age /tmp/big.out
done; done
rm -f /tmp/big.bin
echo done
