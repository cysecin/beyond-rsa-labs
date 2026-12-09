#!/bin/bash
# Lab 10, Phase B (check): what one machine's rpm and dnf do with each package. Usage: runB_rpm_check.sh <label>
# Stage 1: only the RSA key is trusted (a machine that has not taken the new post-quantum key yet).
# Stage 2: the two ML-DSA keys are added. In each stage: rpmkeys -Kv, rpm -i --test with signatures enforced
# (_pkgverify_level all: digests and signatures, the upstream rpm 6 default and Fedora 45's), and, where dnf exists, a real dnf install of the local file with localpkg_gpgcheck=1.
set -u
cd /lab; L=$1; O=out/B; F=$O/check_$L.csv
echo "machine,stage,tool,step,result,rc,message" > $F
row(){ local stage=$1 tool=$2 step=$3 rc=$4 out=$5 ok=$6; res=fail; [ "$ok" = 1 ] && res=ok
  msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-700); echo "$L,$stage,$tool,$step,$res,$rc,\"$msg\"" >> $F; }
RV="rpm-$(rpm --version | awk '{print $3}')"
info="$(rpm --version); $( (rpm -q rpm-sequoia 2>/dev/null | grep -v 'not installed') || (dpkg -l 2>/dev/null | awk '/librpm-sequoia/{print $2" "$3}') || true); dnf: $( (dnf --version 2>/dev/null | head -1) || echo none)"
row 0 $RV versions 0 "$info" 1
(rpmdb --initdb || rpm --initdb) >/dev/null 2>&1
pk(){ out=$(rpmkeys --import $O/keys/$1.asc 2>&1); rc=$?; row $2 $RV import_$1 $rc "$out" $([ $rc = 0 ] && echo 1 || echo 0); }
checks(){ local st=$1
  for p in $O/pkgs/P*.rpm; do b=$(basename $p .rpm)
    out=$(rpmkeys -Kv $p 2>&1); rc=$?; row $st $RV K_$b $rc "$out" $([ $rc = 0 ] && echo 1 || echo 0)
    out=$(rpm -i --test --nodeps --define '_pkgverify_level all' $p 2>&1); rc=$?; row $st $RV install_enforced_$b $rc "$out" $([ $rc = 0 ] && echo 1 || echo 0)
    if command -v dnf >/dev/null; then n=$(rpm -qp --qf '%{NAME}' $p 2>/dev/null)
      out=$(timeout 120 dnf install -y --disablerepo='*' --setopt=localpkg_gpgcheck=1 $p 2>&1); rc=$?
      ok=0; rpm -q $n >/dev/null 2>&1 && ok=1; row $st "dnf" install_$b $rc "$out" $ok; rpm -e $n >/dev/null 2>&1; fi
  done; }
pk KR 1; checks 1
pk KM65 2; pk KM87 2; checks 2
echo "$L done"
