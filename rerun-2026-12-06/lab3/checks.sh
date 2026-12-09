#!/bin/sh
# Three quick checks, each run as written with "your-site" replaced by a lab host name. Usage: checks.sh TAG
# lab.test:443  = NGINX 1.31.10, classical chain (P-384 CAs, P-256 server key), stock settings
# lab.test:8470 = the same NGINX holding ECDSA + ML-DSA-65, stock; lab.test:8471 = the same in server order, two signature algorithms
# classic.lab.test:443 = nginx and OpenSSL exactly as Ubuntu 24.04 LTS ships them (classical key exchange only)
# Check 02 trusts the lab root through CURL_CA_BUNDLE, so its command line stays unchanged. The full output of every
# command is kept in out/checks_raw/; out/checks_<TAG>.txt holds what each command shows.
set -u
TAG=$1; R=/lab/out/checks_raw; mkdir -p $R
keep() { tee $R/${TAG}_$1.txt; }
{
echo "client: $(openssl version)"
command -v curl >/dev/null && echo "curl: $(curl --version | head -1)"
for H in lab.test classic.lab.test; do
  echo "--- check 01, your-site = $H"
  openssl s_client -connect $H:443 -groups X25519MLKEM768:X25519 </dev/null 2>&1 | keep 01_$H | grep -E "group|Temp Key"
done
if command -v curl >/dev/null; then
  for N in 2000 10000 20000; do
    echo "--- check 02, $N-byte token, your-site = lab.test"
    curl -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer $(head -c $N /dev/zero | tr '\0' A)" https://lab.test/
  done
  echo "--- check 02 with --http1.1, 10000-byte token, your-site = lab.test"
  curl --http1.1 -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer $(head -c 10000 /dev/zero | tr '\0' A)" https://lab.test/
fi
for P in 443 8470 8471; do
  echo "--- check 03, your-site = lab.test, port $P"
  openssl s_client -connect lab.test:$P </dev/null 2>&1 | keep 03_$P | grep "Peer signature type"
done
} > /lab/out/checks_$TAG.txt 2>&1
cat /lab/out/checks_$TAG.txt
