#!/bin/bash
# Lab 10 re-run (6 Dec 2026), Phase B2 (make): the apt side of package signing.
# Debian and Ubuntu sign the repository, not each package: the InRelease file lists the hash of the package index,
# and its OpenPGP signature is what apt checks. One small package in a flat repository; its InRelease signed five
# ways with three keys. Runs inside l10-new (Ubuntu 26.10: sq 1.4.0, dpkg-deb), /lab = this folder.
#  KR   : RSA-4096 v4 key (the kind of key Debian and Ubuntu sign their archives with today)
#  KM65 : v6 key, ML-DSA-65+Ed25519 (RFC 9980), signing only
#  KM87 : v6 key, ML-DSA-87+Ed448 (RFC 9980), signing only
# Repositories: R1 RSA only, R2 RSA + ML-DSA-65, R3 RSA + ML-DSA-87, R4 ML-DSA-65 only, R5 ML-DSA-87 only.
# Keyrings for apt's signed-by: ring-rsa.pgp (KR) and ring-all.pgp (KR, KM65, KM87).
set -u
cd /lab; O=out/B2; rm -rf $O; mkdir -p $O/keys $O/repos $O/log
export HOME=/tmp/home SEQUOIA_HOME=/tmp/sqhome
rm -rf $HOME $SEQUOIA_HOME; mkdir -p $HOME $SEQUOIA_HOME
echo "step,tool,rc,seconds,message" > $O/make.csv
run(){ local step=$1 tool=$2; shift 2; local t0=$(date +%s.%N); "$@" > $O/log/$step.out 2> $O/log/$step.err; local rc=$?
  local t=$(awk -v a=$t0 -v b=$(date +%s.%N) 'BEGIN{printf "%.3f", b-a}'); msg=$(cat $O/log/$step.err $O/log/$step.out | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-600)
  echo "$step,$tool,$rc,$t,\"$msg\"" >> $O/make.csv; return $rc; }
SQ="sq-$(sq version 2>&1 | awk '/^sq /{print $2; exit}')"
# keys
run KR_gen $SQ sq key generate --own-key --name "Lab Archive RSA" --email apt-rsa@lab10.test --cipher-suite rsa4k \
    --profile rfc4880 --cannot-encrypt --cannot-authenticate --without-password --expiration never
for s in 65:mldsa65-ed25519 87:mldsa87-ed448; do IFS=: read n cs <<< "$s"
  run KM${n}_gen $SQ sq key generate --own-key --name "Lab Archive ML-DSA-$n" --email apt-mldsa$n@lab10.test --cipher-suite $cs \
      --profile rfc9580 --cannot-encrypt --cannot-authenticate --without-password --expiration never; done
for k in rsa:KR mldsa65:KM65 mldsa87:KM87; do IFS=: read e n <<< "$k"
  sq cert export --cert-email apt-$e@lab10.test > $O/keys/$n.asc 2>/dev/null
  sq packet dearmor $O/keys/$n.asc > $O/keys/$n.pgp 2>/dev/null; done
cat $O/keys/KR.pgp > $O/keys/ring-rsa.pgp
cat $O/keys/KR.pgp $O/keys/KM65.pgp $O/keys/KM87.pgp > $O/keys/ring-all.pgp
{ echo "key,fingerprint,binary_public_bytes"; for k in KR KM65 KM87; do
  echo "$k,$(sq inspect $O/keys/$k.asc 2>/dev/null | awk '/Fingerprint:/{print $2; exit}'),$(stat -c %s $O/keys/$k.pgp)"; done; } > $O/key_sizes.csv
# the package and the repository (flat layout: Packages, Release, InRelease and the .deb in one folder)
D=/tmp/deb; rm -rf $D; mkdir -p $D/DEBIAN $D/usr/share/lab10
printf 'Package: lab10-hello\nVersion: 1.0-1\nArchitecture: all\nMaintainer: Lab 10 <lab@lab10.test>\nDescription: Lab 10 test package (one small text file)\n Used only to test repository signatures.\n' > $D/DEBIAN/control
echo "hello from lab 10" > $D/usr/share/lab10/lab10-hello.txt
B=/tmp/repo; rm -rf $B; mkdir -p $B
run build_deb dpkg-deb dpkg-deb --root-owner-group -Zgzip -b $D $B/lab10-hello_1.0-1_all.deb
DEB=$B/lab10-hello_1.0-1_all.deb
{ dpkg-deb -f $DEB; echo "Filename: ./lab10-hello_1.0-1_all.deb"; echo "Size: $(stat -c %s $DEB)"; echo "SHA256: $(sha256sum $DEB | cut -d' ' -f1)"; } > $B/Packages
{ echo "Origin: CysecIn Lab 10"; echo "Label: Lab 10"; echo "Suite: lab10"; echo "Codename: lab10"
  echo "Date: $(LC_ALL=C date -u -R)"; echo "Architectures: all amd64"; echo "Description: Lab 10 test repository"
  echo "SHA256:"; echo " $(sha256sum $B/Packages | cut -d' ' -f1) $(stat -c %s $B/Packages) Packages"; } > $B/Release
sign(){ local R=$1; shift; mkdir -p $O/repos/$R; cp $B/* $O/repos/$R/
  local signers=(); for e in "$@"; do signers+=(--signer-email "apt-$e@lab10.test"); done
  run sign_$R $SQ sq sign --cleartext "${signers[@]}" --output $O/repos/$R/InRelease $O/repos/$R/Release; }
sign R1_rsa rsa
sign R2_rsa_mldsa65 rsa mldsa65
sign R3_rsa_mldsa87 rsa mldsa87
sign R4_mldsa65 mldsa65
sign R5_mldsa87 mldsa87
# what each InRelease carries
{ echo "repo,inrelease_bytes,release_bytes,signature_bytes"; for d in $O/repos/R*; do r=$(basename $d)
  echo "$r,$(stat -c %s $d/InRelease),$(stat -c %s $d/Release),$(( $(stat -c %s $d/InRelease) - $(stat -c %s $d/Release) ))"; done; } > $O/repo_sizes.csv
for d in $O/repos/R*; do r=$(basename $d); sq packet dump $d/InRelease > $O/log/dump_$r.txt 2>&1
  sq verify --cleartext --signer-file $O/keys/ring-all.pgp $d/InRelease > /dev/null 2> $O/log/sqverify_$r.txt; echo "rc=$?" >> $O/log/sqverify_$r.txt; done
echo made
