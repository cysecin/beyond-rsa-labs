#!/bin/bash
# Lab 10, Phase C (firmware, older device libraries): build the same verifier against the release's own Mbed TLS
# (installed from the Ubuntu archive in a throwaway container) and check the image signed in runC_fw.sh.
# Usage: runC_fw_old.sh <label>
set -u
cd /lab; L=$1; O=out/C
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null 2>&1; apt-get install -y -qq gcc libmbedtls-dev >/dev/null 2>&1
V=$(dpkg -l | awk '/libmbedtls-dev/{print $3}')
out=$(gcc -O2 -Wall -o /tmp/lmsverify tools/lmsverify.c -lmbedcrypto 2>&1); rc=$?
if [ $rc != 0 ]; then lms=$( [ -f /usr/include/mbedtls/lms.h ] && echo "has mbedtls/lms.h" || echo "no mbedtls/lms.h, no LMS functions in this Mbed TLS")
  echo "verify_fw-A_$L,mbedtls-$V,NO_LMS,,\"$lms; compiler: $(echo "$out" | grep -m1 -E 'error' | sed 's/"/""/g')\"" >> $O/fw.csv; echo "$L: $lms"; exit 0; fi
out=$(/tmp/lmsverify $O/keys/fwkey.pub $O/img/fw-A.bin.sig $O/img/fw-A.bin 1000); rc=$?
echo "verify_fw-A_$L,mbedtls-$V,$([ $rc = 0 ] && echo VALID || echo INVALID),,\"$out\"" >> $O/fw.csv; echo "$L: $out"
