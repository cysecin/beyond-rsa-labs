#!/bin/bash
# Lab 10, Phase B (make): one tiny package, signed the old way, the post-quantum way, and both.
# Runs inside l10-new (Ubuntu 26.10: rpm 6.1.0 with rpm-sequoia 1.10.2, GnuPG 2.4.9, Sequoia sq 1.4.0), /lab = this folder.
#  KR   : RSA-4096 v4 key made with GnuPG 2.4.9 (the kind of key Linux distributions sign packages with today)
#  KM65 : Sequoia v6 key, ML-DSA-65+Ed25519 (RFC 9980), signing only
#  KM87 : Sequoia v6 key, ML-DSA-87+Ed448 (RFC 9980), signing only
# Packages: rpm v4 format (what every rpm reads) and rpm v6 format (rpm 6), payload gzip so old rpm can read it.
set -u
cd /lab; O=out/B; rm -rf $O; mkdir -p $O/keys $O/pkgs $O/log
export HOME=/tmp/home GNUPGHOME=/tmp/gnupg SEQUOIA_HOME=/tmp/sqhome
rm -rf $HOME $GNUPGHOME $SEQUOIA_HOME; mkdir -p $HOME $SEQUOIA_HOME; mkdir -m 700 $GNUPGHOME
printf 'auto-key-locate local\nno-auto-key-retrieve\n' > $GNUPGHOME/gpg.conf
echo "step,tool,rc,seconds,message" > $O/make.csv
run(){ local step=$1 tool=$2; shift 2; local t0=$(date +%s.%N); "$@" > $O/log/$step.out 2> $O/log/$step.err; local rc=$?
  local t=$(awk -v a=$t0 -v b=$(date +%s.%N) 'BEGIN{printf "%.3f", b-a}'); msg=$(cat $O/log/$step.err $O/log/$step.out | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-600)
  echo "$step,$tool,$rc,$t,\"$msg\"" >> $O/make.csv; return $rc; }
# keys
run KR_gen gpg-2.4.9 gpg --batch --yes --pinentry-mode loopback --passphrase '' --quick-gen-key 'Lab Packages RSA <rpm-rsa@lab10.test>' rsa4096 sign never
gpg --armor --export rpm-rsa@lab10.test > $O/keys/KR.asc
for s in 65:mldsa65-ed25519 87:mldsa87-ed448; do IFS=: read n cs <<< "$s"
  run KM${n}_gen sq-1.4.0 sq key generate --own-key --name "Lab Packages ML-DSA-$n" --email rpm-mldsa$n@lab10.test --cipher-suite $cs \
      --profile rfc9580 --cannot-encrypt --cannot-authenticate --without-password --expiration never
  sq cert export --cert-email rpm-mldsa$n@lab10.test > $O/keys/KM$n.asc 2>/dev/null; done
FR=$(gpg --with-colons --list-keys rpm-rsa@lab10.test | awk -F: '$1=="fpr"{print $10; exit}')
F65=$(sq inspect $O/keys/KM65.asc 2>/dev/null | awk '/Fingerprint:/{print $2; exit}'); F87=$(sq inspect $O/keys/KM87.asc 2>/dev/null | awk '/Fingerprint:/{print $2; exit}')
echo "KR=$FR KM65=$F65 KM87=$F87" > $O/keys/fingerprints.txt
{ echo "key,armored_public_bytes,binary_public_bytes"; for k in KR KM65 KM87; do echo "$k,$(stat -c %s $O/keys/$k.asc),$(sq packet dearmor $O/keys/$k.asc 2>/dev/null | wc -c)"; done; } > $O/key_sizes.csv
# packages
B=(--define "_topdir /tmp/rpmbuild" --define "_binary_payload w9.gzdio" --define "_source_payload w9.gzdio")
run build_v4 rpmbuild-6.1.0 rpmbuild -bb "${B[@]}" --define "_rpmformat 4" --define "pkgname lab10-hello" pkg/lab10-hello.spec
run build_v6 rpmbuild-6.1.0 rpmbuild -bb "${B[@]}" --define "_rpmformat 6" --define "pkgname lab10-hello6" pkg/lab10-hello.spec
cp /tmp/rpmbuild/RPMS/noarch/lab10-hello-1.0-1.noarch.rpm $O/pkgs/P0_v4_unsigned.rpm
cp /tmp/rpmbuild/RPMS/noarch/lab10-hello6-1.0-1.noarch.rpm $O/pkgs/P5_v6_unsigned.rpm
SR=(rpmsign --addsign -D "_openpgp_sign gpg" -D "_gpg_name $FR")
S65=(rpmsign --addsign -D "_openpgp_sign sq" -D "_openpgp_sign_id $F65")
S87=(rpmsign --addsign -D "_openpgp_sign sq" -D "_openpgp_sign_id $F87")
cp $O/pkgs/P0_v4_unsigned.rpm $O/pkgs/P1_v4_rsa.rpm;         run sign_P1_rsa rpmsign-6.1.0 "${SR[@]}" $O/pkgs/P1_v4_rsa.rpm
cp $O/pkgs/P1_v4_rsa.rpm $O/pkgs/P2_v4_rsa+mldsa65.rpm;      run sign_P2_mldsa65 rpmsign-6.1.0 "${S65[@]}" --rpmv6 $O/pkgs/P2_v4_rsa+mldsa65.rpm
cp $O/pkgs/P1_v4_rsa.rpm $O/pkgs/P3_v4_rsa+mldsa87.rpm;      run sign_P3_mldsa87 rpmsign-6.1.0 "${S87[@]}" --rpmv6 $O/pkgs/P3_v4_rsa+mldsa87.rpm
cp $O/pkgs/P0_v4_unsigned.rpm $O/pkgs/P4_v4_mldsa87.rpm;     run sign_P4_mldsa87_only rpmsign-6.1.0 "${S87[@]}" --rpmv6 $O/pkgs/P4_v4_mldsa87.rpm
cp $O/pkgs/P5_v6_unsigned.rpm $O/pkgs/P6_v6_rsa+mldsa87.rpm; run sign_P6_rsa rpmsign-6.1.0 "${SR[@]}" $O/pkgs/P6_v6_rsa+mldsa87.rpm
                                                             run sign_P6_mldsa87 rpmsign-6.1.0 "${S87[@]}" $O/pkgs/P6_v6_rsa+mldsa87.rpm
# what each package carries
{ echo "package,bytes,extra_bytes_over_unsigned"; for f in $O/pkgs/*.rpm; do b=$(basename $f); base=$O/pkgs/P0_v4_unsigned.rpm
  case $b in P5*|P6*) base=$O/pkgs/P5_v6_unsigned.rpm;; esac; echo "$b,$(stat -c %s $f),$(( $(stat -c %s $f) - $(stat -c %s $base) ))"; done; } > $O/pkg_sizes.csv
for f in $O/pkgs/*.rpm; do b=$(basename $f .rpm); rpm -qp --qf '%{RPMFORMAT}' $f > $O/log/fmt_$b.txt 2>&1
  rpm -qp --qf 'RSAHEADER: %{RSAHEADER:pgpsig}\n[OPENPGP: %{OPENPGP:pgpsig}\n]' $f > $O/log/sigs_$b.txt 2>/dev/null; done
echo made
