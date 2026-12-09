#!/bin/bash
# Lab 10 re-run (6 Dec 2026), Phase B2 (check): what one machine's apt does with each signed repository.
# Usage: runB_apt_check.sh <label>   (needs runB_apt_make.sh first; runs as root in the machine's own image)
# Stage 1: signed-by holds only the RSA key (a machine that has not taken the new post-quantum key yet).
# Stage 2: signed-by names one keyring file holding the RSA key and both ML-DSA keys.
# Stage 3: signed-by names three files, one key each (how distributions ship archive keys).
# In each stage and for each repository: apt-get update (checks the InRelease signature) and, if the package index
# was accepted, a real apt-get install of the package (checks the package against the signed index).
set -u
cd /lab; L=$1; O=out/B2; F=$O/check_$L.csv
echo "machine,stage,tool,step,result,rc,message" > $F
row(){ local stage=$1 tool=$2 step=$3 rc=$4 out=$5 ok=$6; res=fail; [ "$ok" = 1 ] && res=ok
  msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//' | cut -c1-900); echo "$L,$stage,$tool,$step,$res,$rc,\"$msg\"" >> $F; }
AV="apt-$(apt-get --version | awk 'NR==1{print $2}')"
ver(){ dpkg-query -W -f '${Package} ${Version}' "$1" 2>/dev/null || echo "$1 not installed"; }
info="$(apt-get --version | head -1); $(ver gpgv); $(ver sqv); $(. /etc/os-release; echo $PRETTY_NAME); verifier settings: $(apt-config dump 2>/dev/null | grep -iE 'sqv|gpgv' | tr '\n' ' ')"
row 0 $AV versions 0 "$info" 1
# which program apt runs to check signatures (apt 3 can use sqv, older apt runs gpgv)
t=/tmp/apt-probe; rm -rf $t; mkdir -p $t/lists/partial $t/cache/archives/partial $t/parts
echo "deb [signed-by=/lab/$O/keys/ring-rsa.pgp] file:/lab/$O/repos/R1_rsa ./" > $t/sources.list
probe=$(apt-get -o Dir::Etc::SourceList=$t/sources.list -o Dir::Etc::SourceParts=$t/parts -o Dir::State::Lists=$t/lists \
  -o Dir::Cache=$t/cache -o APT::Sandbox::User=root -o Debug::Acquire::gpgv=1 -o Debug::Acquire::sqv=1 update 2>&1 \
  | grep -oE '(/usr/bin/)?(sqv|gpgv)[^ ]*' | sort -u | tr '\n' ' ')
row 0 $AV verifier 0 "${probe:-unknown}" 1
K=/lab/$O/keys
for stage in 1 2 3; do case $stage in 1) ring=$K/ring-rsa.pgp;; 2) ring=$K/ring-all.pgp;; 3) ring=$K/KR.pgp,$K/KM65.pgp,$K/KM87.pgp;; esac
  for d in $O/repos/R*; do R=$(basename $d)
    t=/tmp/apt-$stage-$R; rm -rf $t; mkdir -p $t/lists/partial $t/cache/archives/partial $t/parts
    echo "deb [signed-by=$ring] file:/lab/$O/repos/$R ./" > $t/sources.list
    A=(-o Dir::Etc::SourceList=$t/sources.list -o Dir::Etc::SourceParts=$t/parts -o Dir::State::Lists=$t/lists
       -o Dir::Cache=$t/cache -o APT::Sandbox::User=root -o Acquire::Languages=none)
    out=$(apt-get "${A[@]}" update 2>&1); rc=$?
    ok=0; if [ $rc = 0 ] && ls $t/lists/*Packages* >/dev/null 2>&1 && ! echo "$out" | grep -qE '^(W|E|Err):'; then ok=1; fi
    row $stage $AV update_$R $rc "$(echo "$out" | grep -E '^(W|E|Err|Get|Hit|Ign):|NO_PUBKEY|signature|Signature' | head -12)" $ok
    if ls $t/lists/*Packages* >/dev/null 2>&1; then
      out=$(DEBIAN_FRONTEND=noninteractive apt-get "${A[@]}" install -y lab10-hello 2>&1); rc=$?
      ok=0; dpkg -s lab10-hello >/dev/null 2>&1 && ok=1
      row $stage $AV install_$R $rc "$(echo "$out" | grep -E '^(W|E|Err):|WARNING|authenticated|Setting up' | head -8)" $ok
      dpkg -r lab10-hello >/dev/null 2>&1
    else
      row $stage $AV install_$R - "not tried: apt kept no package index for this repository" 0
    fi
  done
done
echo "$L done"
