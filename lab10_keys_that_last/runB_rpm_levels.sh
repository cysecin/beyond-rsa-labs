#!/bin/bash
# Lab 10, Phase B side check: what each rpm enforcement level does with the RSA-signed v4 package (P1) and the
# unsigned one (P0) when the RSA key is trusted. Usage: runB_rpm_levels.sh <label>   (needs runB_rpm_make.sh first)
set -u
cd /lab; L=$1; O=out/B; F=$O/levels_$L.csv
echo "machine,rpm,default_level,package,level,result,rc,message" > $F
(rpmdb --initdb || rpm --initdb) >/dev/null 2>&1
rpmkeys --import $O/keys/KR.asc >/dev/null 2>&1
RV=$(rpm --version | awk '{print $3}'); DL=$(rpm --eval '%{?_pkgverify_level}'); [ -z "$DL" ] && DL="(not set)"
for p in P0_v4_unsigned P1_v4_rsa; do
  for lv in default digest signature all; do
    if [ $lv = default ]; then out=$(rpm -i --test --nodeps $O/pkgs/$p.rpm 2>&1); rc=$?
    else out=$(rpm -i --test --nodeps --define "_pkgverify_level $lv" $O/pkgs/$p.rpm 2>&1); rc=$?; fi
    res=fail; [ $rc = 0 ] && res=ok
    msg=$(echo "$out" | grep -v -E 'should not be used directly|assuming you know' | tr '\r\n\t' '   ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//')
    echo "$L,$RV,$DL,$p,$lv,$res,$rc,\"$msg\"" >> $F
  done
done
echo "$L done"
