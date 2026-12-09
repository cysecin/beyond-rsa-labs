# Lab 1: the first packet and the first token test

Measures the size of the TLS ClientHello with classical and hybrid key exchange, and sends a signed login token in
each of 8 algorithms to NGINX, in an `Authorization` header and in a cookie.

## Run it

Needs only Docker.

    sh run_lab.sh

`run_lab.sh` runs `inside.sh` in the `nginx:1.29` image (Debian 13, OpenSSL 3.5). `inside.sh`:

1. makes a throwaway server certificate and one token per algorithm (ES256, ML-DSA-44, ML-DSA-65, ML-DSA-87,
   SLH-DSA-SHA2-128f, SLH-DSA-SHA2-128s, SLH-DSA-SHA2-192s, SLH-DSA-SHA2-256f), all over the same fixed claim set;
2. starts NGINX twice: `nginx-8k.conf` (the stock header buffers) and `nginx-16k.conf` (16 KB);
3. sends each token as a header and as a cookie, and records the HTTP status;
4. connects with `openssl s_client` offering X25519, X25519MLKEM768, and both, and records the ClientHello and
   ServerHello sizes.

Output lands in `out/`. The keys and tokens are deleted at the end of the run.
