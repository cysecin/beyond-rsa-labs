#!/bin/bash
# Phase F: signed SAML login addresses. F1: build a SAML 2.0 AuthnRequest for the HTTP-Redirect binding signed with
# RSA-SHA256, ECDSA P-256 and ML-DSA-44/65/87 (SigAlg URIs from draft-eastlake-rfc9231bis-xmlsec-uris-11) and fetch each
# address from the five servers over HTTP/1.1, HTTP/2 and HTTP/3. F2: pad the ML-DSA-87 address to 7,600-66,000 bytes
# and find the longest address each server answers.
cd "$(dirname "$0")"
mkdir -p out/F/urllen
./tools/lab8 samlurl -out out/F/saml -base https://nginx.lab8.test/saml/sso \
  -uris "http://www.w3.org/2026/08/xmldsig-more#ml-dsa-44,http://www.w3.org/2026/08/xmldsig-more#ml-dsa-65,http://www.w3.org/2026/08/xmldsig-more#ml-dsa-87" \
  > out/F/saml_sizes.csv
: > out/F/saml_fetch.jsonl
for s in nginx envoy haproxy caddy node; do for p in h1 h2 h3; do
  [ $s = node ] && [ $p = h3 ] && continue
  docker exec l8-client /lab/tools/lab8 fetch -proto $p -host $s.lab8.test -label $s /out/F/saml/RSA-SHA256.url \
    /out/F/saml/ECDSA-P256.url /out/F/saml/ML-DSA-44.url /out/F/saml/ML-DSA-65.url /out/F/saml/ML-DSA-87.url >> out/F/saml_fetch.jsonl
done; done
python3 - <<'PY'
u = open('out/F/saml/ML-DSA-87.url').read()
for L in [7600, 8000, 8150, 8200, 9000, 12000, 16000, 17000, 33000, 66000]:
    open(f'out/F/urllen/{L}.url', 'w').write(u + '&pad=' + 'a' * (L - len(u) - len('&pad=')))
PY
: > out/F/urllen.jsonl
for s in nginx envoy haproxy caddy node; do for p in h1 h2 h3; do
  [ $s = node ] && [ $p = h3 ] && continue
  docker exec l8-client sh -c "/lab/tools/lab8 fetch -proto $p -host $s.lab8.test -label $s \$(ls /out/F/urllen/*.url | sort -t/ -k5 -n)" >> out/F/urllen.jsonl
done; done
echo PHASE_F_DONE
