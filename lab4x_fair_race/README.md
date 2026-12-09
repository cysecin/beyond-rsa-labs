# Lab 4x: the fair race

ML-DSA, ECDSA P-256, Ed25519 and RSA-2048 signing and verifying in every library that ships ML-DSA, each built from a
pinned source, timed the same way on one pinned core.

## Run it

    bash run.sh          # builds the libraries, then 3 interleaved rounds pinned to CPU 1 (about 45 minutes)
    bash run_dotnet.sh   # .NET 10 on three official images, with an OpenSSL 3.5 control in every round

Needs git, cmake, ninja, gcc/g++, perl, Go, curl, Docker, taskset and python3. Only source and package downloads
leave the machine. `CPU`, `ROUNDS`, `SECS` and `WORK` (the build folder, default `~/work/lab4x`) can be set in the
environment. `bash run.sh build` and `bash run.sh bench` run one half.

| Implementation | Timed with |
|---|---|
| OpenSSL 3.5 (the `nginx:1.29` image, Debian 13 package) | `openssl speed` |
| OpenSSL 4.1.1, built from the tag | `openssl speed` |
| liboqs 0.16.0, default build (AVX2) and plain C build | `tests/speed_sig` |
| AWS-LC 5.15.0 | `bssl speed` |
| BoringSSL main, pinned commit (no releases) | `bssl_bench` (Google Benchmark) |
| Java 25 (Microsoft build of OpenJDK) and Bouncy Castle 1.87 | `bench/Bench.java` |
| Go 1.27.4 standard library (`crypto/mldsa`) and Cloudflare CIRCL 1.6.5 | `bench/go/main.go` |
| .NET 10 on Ubuntu 24.04, Ubuntu 26.04 and Alpine 3.24 | `bench/dotnet/Program.cs` |

Same rules for every implementation: one core (`taskset` or `docker --cpuset-cpus`), 3 seconds per operation after a
warm-up, rounds interleaved. ML-DSA signing repeats an internal step until a candidate passes, so every harness signs
with fresh randomness and a new message on every call (CIRCL through `SignTo(..., randomized=true)`).

Raw tool output lands in `out/raw/`, with every version, commit and image digest in `out/versions.txt`.
