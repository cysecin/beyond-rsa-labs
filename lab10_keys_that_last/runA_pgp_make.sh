#!/bin/bash
# Lab 10, Phase A2 (make): OpenPGP keys and backups. Runs inside l10-new with /lab = this folder and /opt = ./opt.
#  K1 classic  : GnuPG 2.4.9 default key (Ed25519 + X25519), no passphrase (like an unattended backup key)
#  K1p classic : the same kind of key protected with the lab passphrase (LABPASS), exported protected
#  K2 kyber    : GnuPG 2.5.24 "pqc" key (LibrePGP Kyber: Brainpool P-384 primary + Kyber-768/Brainpool P-256 subkey)
#  K3 rfc9980  : Sequoia sq 1.4.0, cipher suite mldsa65-ed25519, profile rfc9580 (RFC 9980)
#  K3b rfc9980e: Sequoia sq 1.4.0, profile rfc9580, Ed25519 signing + ML-KEM-768+X25519 encryption (classic signatures)
#  K4 gpg9980  : GnuPG 2.5.24 with --allow-9980, its "pqc9980" shortcut (Ed25519 v6 + ML-KEM-768/Brainpool P-384).
#               Its ML-KEM-768+X25519 subkey ("mlk768") is attempted first and recorded (K4x_*).
# Backups M1..M8: see the CSV. The lab passphrase for M8 comes from LABPASS and is never written down.
set -u
cd /lab; O=out/A/pgp; rm -rf $O; mkdir -p $O/keys $O/msgs $O/log
G24=/usr/bin/gpg; G25=/opt/gnupg-2.5.24/bin/gpg; D=data/backup-1MiB.bin
BP=(--batch --yes --pinentry-mode loopback --passphrase "")
rm -rf /tmp/g24 /tmp/g25 /tmp/g25x /tmp/g25y /tmp/sq; mkdir -m 700 /tmp/g24 /tmp/g25 /tmp/g25x /tmp/g25y /tmp/sq
# no network lookups: a key that is missing or unusable must fail as such, not as a failed web key lookup
for h in g24 g25 g25x g25y; do printf 'auto-key-locate local\nno-auto-key-retrieve\n' > /tmp/$h/gpg.conf; done
echo "step,tool,rc,message" > $O/make.csv
run(){ local step=$1 tool=$2; shift 2; "$@" > $O/log/$step.out 2> $O/log/$step.err; local rc=$?
  msg=$(cat $O/log/$step.err | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-600)
  echo "$step,$tool,$rc,\"$msg\"" >> $O/make.csv; return $rc; }
# keys
run K1_gen gpg-2.4.9 $G24 --homedir /tmp/g24 "${BP[@]}" --quick-gen-key 'Lab Classic <classic@lab10.test>' default default never
run K1p_gen gpg-2.4.9 $G24 --homedir /tmp/g24 --batch --yes --pinentry-mode loopback --passphrase "$LABPASS" --quick-gen-key 'Lab Classic Pass <classpass@lab10.test>' default default never
run K2_gen gpg-2.5.24 $G25 --homedir /tmp/g25 "${BP[@]}" --quick-gen-key 'Lab Kyber <kyber@lab10.test>' pqc default never
run K3_gen sq-1.4.0 sq --home /tmp/sq key generate --own-key --name 'Lab RFC9980' --email rfc9980@lab10.test \
    --cipher-suite mldsa65-ed25519 --profile rfc9580 --without-password --expiration never
run K3b_gen sq-1.4.0 sq --home /tmp/sq key generate --own-key --name 'Lab RFC9980e' --email rfc9980e@lab10.test \
    --signing-algorithm ed25519 --encryption-algorithm mlkem768-x25519 --profile rfc9580 --without-password --expiration never
run K4x_gen gpg-2.5.24 $G25 --homedir /tmp/g25y --allow-9980 "${BP[@]}" --quick-gen-key 'Lab X9980 <x9980@lab10.test>' ietf27 cert,sign never
F4=$($G25 --homedir /tmp/g25y --allow-9980 --with-colons --list-keys x9980@lab10.test | awk -F: '$1=="fpr"{print $10; exit}')
run K4x_addkey_mlk768 gpg-2.5.24 $G25 --homedir /tmp/g25y --allow-9980 "${BP[@]}" --quick-add-key "$F4" mlk768 encr never
run K4_gen gpg-2.5.24 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --quick-gen-key 'Lab GPG9980 <gpg9980@lab10.test>' pqc9980 default never
# exports (binary)
$G24 --homedir /tmp/g24 --export classic@lab10.test > $O/keys/K1.pub
$G24 --homedir /tmp/g24 "${BP[@]}" --export-secret-keys classic@lab10.test > $O/keys/K1.sec
$G24 --homedir /tmp/g24 --export classpass@lab10.test > $O/keys/K1p.pub
$G24 --homedir /tmp/g24 --batch --yes --pinentry-mode loopback --passphrase "$LABPASS" --export-secret-keys classpass@lab10.test > $O/keys/K1p.sec
$G25 --homedir /tmp/g25 --export kyber@lab10.test > $O/keys/K2.pub
$G25 --homedir /tmp/g25 "${BP[@]}" --export-secret-keys kyber@lab10.test > $O/keys/K2.sec
sq --home /tmp/sq cert export --cert-email rfc9980@lab10.test | sq packet dearmor > $O/keys/K3.pub
sq --home /tmp/sq key export --cert-email rfc9980@lab10.test | sq packet dearmor > $O/keys/K3.sec
sq --home /tmp/sq cert export --cert-email rfc9980e@lab10.test | sq packet dearmor > $O/keys/K3b.pub
sq --home /tmp/sq key export --cert-email rfc9980e@lab10.test | sq packet dearmor > $O/keys/K3b.sec
$G25 --homedir /tmp/g25x --allow-9980 --export gpg9980@lab10.test > $O/keys/K4.pub
run K4_export_secret gpg-2.5.24 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --export-secret-keys --output $O/keys/K4.sec gpg9980@lab10.test
for h in g24:K1:classic g25:K2:kyber g25x:K4:gpg9980 g25y:K4x:x9980; do IFS=: read hd k e <<< "$h"
  g=$G25; [ $hd = g24 ] && g=$G24; x=; [ $hd = g25x -o $hd = g25y ] && x=--allow-9980
  $g --homedir /tmp/$hd $x --with-colons --list-keys $e@lab10.test > $O/keys/$k.colons 2>/dev/null; done
for k in K1 K1p K2 K3 K3b K4; do sq inspect $O/keys/$k.pub > $O/keys/$k.inspect 2>&1; done
{ echo "key,public_bytes,secret_bytes"; for k in K1 K1p K2 K3 K3b K4; do echo "$k,$(stat -c %s $O/keys/$k.pub),$(stat -c %s $O/keys/$k.sec 2>/dev/null || echo 0)"; done; } > $O/key_sizes.csv
# backups
run M1_enc gpg-2.4.9 $G24 --homedir /tmp/g24 "${BP[@]}" --trust-model always -r classic@lab10.test -o $O/msgs/M1.gpg -e $D
run M1p_enc gpg-2.4.9 $G24 --homedir /tmp/g24 "${BP[@]}" --trust-model always -r classpass@lab10.test -o $O/msgs/M1p.gpg -e $D
run M2_enc gpg-2.5.24 $G25 --homedir /tmp/g25 "${BP[@]}" --trust-model always -r kyber@lab10.test -o $O/msgs/M2.gpg -e $D
run M3_enc sq-1.4.0 sq --home /tmp/sq encrypt --for-file $O/keys/K3.pub --without-signature --binary --output $O/msgs/M3.pgp $D
run M4_enc gpg-2.5.24-9980 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --trust-model always -r gpg9980@lab10.test -o $O/msgs/M4.gpg -e $D
run M4_open_same_home gpg-2.5.24-9980 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" -o /tmp/m4.out -d $O/msgs/M4.gpg
cmp -s /tmp/m4.out $D && echo "M4_open_same_home,compare,0,\"plaintext matches\"" >> $O/make.csv; rm -f /tmp/m4.out
run K3_into_gpg25x gpg-2.5.24-9980 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --import $O/keys/K3.pub
run K3b_into_gpg25x gpg-2.5.24-9980 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --import $O/keys/K3b.pub
run M5_enc gpg-2.5.24-9980 $G25 --homedir /tmp/g25x --allow-9980 "${BP[@]}" --trust-model always -r rfc9980e@lab10.test -o $O/msgs/M5.gpg -e $D
run M6_enc sq-1.4.0 sq --home /tmp/sq encrypt --for-file $O/keys/K4.pub --without-signature --binary --output $O/msgs/M6.pgp $D
run K3b_into_gpg25 gpg-2.5.24 $G25 --homedir /tmp/g25 "${BP[@]}" --import $O/keys/K3b.pub
run M7_enc gpg-2.5.24 $G25 --homedir /tmp/g25 "${BP[@]}" --trust-model always -r rfc9980e@lab10.test -o $O/msgs/M7.gpg -e $D
run M9_enc sq-1.4.0 sq --home /tmp/sq encrypt --for-file $O/keys/K3b.pub --without-signature --binary --output $O/msgs/M9.pgp $D
run K2_into_sq sq-1.4.0 sq --home /tmp/sq cert import $O/keys/K2.pub
run M10_enc sq-1.4.0 sq --home /tmp/sq encrypt --for-file $O/keys/K2.pub --without-signature --binary --output $O/msgs/M10.pgp $D
run M8_enc gpg-2.4.9 $G24 --homedir /tmp/g24 --batch --yes --pinentry-mode loopback --passphrase "$LABPASS" --symmetric --cipher-algo AES256 -o $O/msgs/M8.gpg $D
# an old GnuPG asked to encrypt to the post-quantum keys
for k in K2:kyber K3:rfc9980 K3b:rfc9980e K4:gpg9980; do IFS=: read kk e <<< "$k"
  run old_import_$kk gpg-2.4.9 $G24 --homedir /tmp/g24 "${BP[@]}" --import $O/keys/$kk.pub
  run old_enc_$kk gpg-2.4.9 $G24 --homedir /tmp/g24 "${BP[@]}" --trust-model always -r $e@lab10.test -o /tmp/x.gpg -e $D; rm -f /tmp/x.gpg; done
# message sizes and the size of the packet that carries the session key (PKESK) for the recipient
{ echo "message,bytes,overhead_over_1MiB,pkesk_bytes,pkesk_algo"; for f in $O/msgs/*; do s=$(stat -c %s $f)
  sq packet dump $f > $O/log/dump_$(basename $f).txt 2>&1
  pk=$(grep -m1 "Public-Key Encrypted Session Key Packet" $O/log/dump_$(basename $f).txt | grep -oE "[0-9]+ bytes" | cut -d' ' -f1)
  al=$(grep -m1 "Pk algo" $O/log/dump_$(basename $f).txt | sed 's/.*Pk algo: //')
  echo "$(basename $f),$s,$((s-1048576)),${pk:-},\"${al:-}\""; done; } > $O/msg_sizes.csv
echo made
