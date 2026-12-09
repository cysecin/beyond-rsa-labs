#!/bin/bash
# Lab 10, Phase A2 (open): try every OpenPGP backup with the tools of one machine. Usage: runA_pgp_open.sh <label>
# Each gpg gets a fresh home, imports the exportable secret keys (K1, K1p, K2, K3, K3b), then opens the backups.
# GnuPG 2.5.24 could not export K4's secret key, so M4 is only opened on the machine that made it (make step).
# A backup counts as opened only if the tool says so AND the output's SHA-256 equals the original's
# (Fedora 44 and AlmaLinux 9 container images have no cmp). The lab passphrase comes from LABPASS, never written down.
# sq is not tried on K1p/M1p: in a side check sq 1.3.1 and 1.4.0 did not accept the passphrase of a GnuPG 2.4.9
# protected export (sq's own protected keys worked); we did not find out why, so that pair is left out.
set -u
cd /lab; L=$1; O=out/A/pgp; F=$O/open_$L.csv; D=data/backup-1MiB.bin; DS=$(sha256sum < $D | cut -d' ' -f1)
mkdir -p $O/listings; echo "machine,tool,step,result,message" > $F
same(){ [ -s /tmp/o.bin ] && [ "$(sha256sum < /tmp/o.bin | cut -d' ' -f1)" = "$DS" ]; }
row(){ local tool=$1 step=$2 rc=$3 out=$4 ok=$5; res=fail; [ "$rc" = 0 ] && [ "$ok" = 1 ] && res=ok
  msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-500); echo "$L,$tool,$step,$res,\"$msg\"" >> $F; }
tools=()
[ -x /usr/bin/gpg ] && tools+=("gpg-$(/usr/bin/gpg --version | head -1 | awk '{print $3}')|/usr/bin/gpg|")
[ -x /opt/gnupg-2.5.24/bin/gpg ] && tools+=("gpg-2.5.24|/opt/gnupg-2.5.24/bin/gpg|" "gpg-2.5.24-allow9980|/opt/gnupg-2.5.24/bin/gpg|--allow-9980")
for t in "${tools[@]}"; do IFS='|' read name bin extra <<< "$t"
  H=$(mktemp -d); chmod 700 $H; printf 'auto-key-locate local\nno-auto-key-retrieve\n' > $H/gpg.conf
  G=($bin --homedir $H $extra --batch --yes --pinentry-mode loopback)
  for k in K1 K1p K2 K3 K3b; do pw=""; [ $k = K1p ] && pw="$LABPASS"
    out=$("${G[@]}" --passphrase "$pw" --import $O/keys/$k.sec 2>&1); rc=$?; row $name import_$k $rc "$out" 1; done
  $bin --homedir $H $extra -K --with-keygrip > $O/listings/${L}_$name.txt 2>&1
  for m in M1.gpg M1p.gpg M2.gpg M3.pgp M9.pgp M4.gpg M8.gpg; do
    [ -f $O/msgs/$m ] || continue; pw=""; [ $m = M8.gpg -o $m = M1p.gpg ] && pw="$LABPASS"
    rm -f /tmp/o.bin; out=$("${G[@]}" --passphrase "$pw" -o /tmp/o.bin -d $O/msgs/$m 2>&1); rc=$?
    # GnuPG in batch mode sometimes refuses a correct passphrase on the first try (seen 1 in 3 replays with 2.4.8):
    # try once more after 2 s and keep both answers in the row
    if [ -n "$pw" ] && [ $rc != 0 ] && echo "$out" | grep -q "Bad passphrase"; then sleep 2; rm -f /tmp/o.bin
      out2=$("${G[@]}" --passphrase "$pw" -o /tmp/o.bin -d $O/msgs/$m 2>&1); rc=$?; out="[1st try] $out [2nd try] $out2"; fi
    ok=0; same && ok=1; row $name open_${m%.*} $rc "$out" $ok; rm -f /tmp/o.bin
  done
  gpgconf --homedir $H --kill all >/dev/null 2>&1; /opt/gnupg-2.5.24/bin/gpgconf --homedir $H --kill all >/dev/null 2>&1; rm -rf $H
done
# in-place upgrade: a home that GnuPG 2.4 made, then opened by GnuPG 2.5.24 (no export or import in between)
if [ -x /usr/bin/gpg ] && [ -x /opt/gnupg-2.5.24/bin/gpg ]; then
  H=$(mktemp -d); chmod 700 $H; printf 'auto-key-locate local\nno-auto-key-retrieve\n' > $H/gpg.conf
  /usr/bin/gpg --homedir $H --batch --yes --pinentry-mode loopback --passphrase "" --import $O/keys/K1.sec >/dev/null 2>&1
  gpgconf --homedir $H --kill all >/dev/null 2>&1
  rm -f /tmp/o.bin; out=$(/opt/gnupg-2.5.24/bin/gpg --homedir $H --batch --yes --pinentry-mode loopback --passphrase "" -o /tmp/o.bin -d $O/msgs/M1.gpg 2>&1); rc=$?
  ok=0; same && ok=1; row "gpg-2.4.9-home-opened-by-2.5.24" open_M1_in_place $rc "$out" $ok; rm -f /tmp/o.bin
  /opt/gnupg-2.5.24/bin/gpgconf --homedir $H --kill all >/dev/null 2>&1; rm -rf $H
fi
if command -v sq >/dev/null; then name="sq-$(sq version 2>&1 | head -1 | awk '{print $2}')"; S=$(mktemp -d)
  for pair in M1.gpg:K1 M2.gpg:K2 M3.pgp:K3 M9.pgp:K3b M4.gpg:K3b; do IFS=: read m k <<< "$pair"
    [ -f $O/msgs/$m ] || continue
    rm -f /tmp/o.bin; out=$(sq --home $S decrypt --recipient-file $O/keys/$k.sec --output /tmp/o.bin $O/msgs/$m 2>&1); rc=$?
    ok=0; same && ok=1; row $name open_${m%.*}_with_$k $rc "$out" $ok; rm -f /tmp/o.bin
  done
  rm -f /tmp/o.bin; out=$(python3 tools/ttyrun.py LABPASS sq --home $S decrypt --output /tmp/o.bin $O/msgs/M8.gpg 2>&1); rc=$?
  ok=0; same && ok=1; row $name open_M8 $rc "$out" $ok; rm -f /tmp/o.bin
fi
echo "$L done"
