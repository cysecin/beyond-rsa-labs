# Lab 5: JWT libraries and an ML-DSA-65 token

Fourteen JWT libraries in Node.js, Python, Go and Java each get three tokens with the same claims: an ES256 token (the
control, which must verify), an ML-DSA-65 token (header `alg: ML-DSA-65`, key type `AKP`), and the ML-DSA-65 token
with one signature character changed (which must be rejected).

## Run it

The quickest way is the re-run, one script in Docker with every version pinned:
[`../rerun-2026-12-06/lab5/run.sh`](../rerun-2026-12-06/lab5/run.sh). By hand, from this folder:

```sh
mkdir -p out && node gen.mjs         # Node.js 24 or newer (OpenSSL 3.5): tokens and public keys in keys/
(cd node && npm install && node test.mjs)                       # jose, jsonwebtoken, fast-jwt
pip install jwcrypto PyJWT joserfc Authlib python-jose cryptography && python3 -I python/test.py
(cd go && go run .)                                             # go-jose, golang-jwt
(cd java && mvn -q dependency:copy-dependencies -DoutputDirectory=lib \
  && javac -cp "lib/*" -d build src/main/java/Lab5.java && java -cp "build:lib/*" Lab5)   # with Bouncy Castle
```

Each test writes one CSV row per library and token to `out/`.
