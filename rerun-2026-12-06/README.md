# Re-runs, 6 December 2026

The same setups pinned to the newest stable release of each product on 6 December 2026, plus the LTS lines in wide
use. Pinned versions: [`VERSIONS.md`](VERSIONS.md). Each script's header gives its usage; output lands in each
folder's `out/`.

## Before the labs

    sh pull.sh            # every pinned image, through the Docker Hub mirror (mirror.gcr.io), tagged with its plain name
    sh pull_after4x.sh    # the images Labs 10, 11 and 12 need (after Lab 4x, which benchmarks alone)
    docker run --rm -v "$PWD/pw:/pw" -w /pw mcr.microsoft.com/playwright:v1.65.2-noble npm ci   # Playwright for the browser scripts

## What each folder repeats

| Folder | Setup | Run |
|---|---|---|
| `lab1/` | Lab 1 on NGINX 1.31.10 (Debian 13, OpenSSL 3.5.9) | `sh run_lab.sh` |
| `lab1x/` | Seven web servers on their newest releases, plus NGINX stable, HAProxy LTS and Node.js 24 LTS | `sh run_lab.sh` |
| `lab1x/lts/` | NGINX and Apache as each supported LTS distribution ships them | `sh build_images.sh`, then `sh run_lts_packages.sh` |
| `cookie/` | The cookie test in Chromium, Firefox and WebKit, over HTTPS with a `Secure` cookie and over plain HTTP | `sh run.sh` (copy `jwt_*.txt` from Lab 1x's `gen.sh` into `tokens/` first) |
| `hello159/` | What Firefox, Chromium and WebKit 159 send first | `run.sh` inside the Playwright image, this folder at `/w` and `../pw` at `/pw` |
| `lab3/` | Certificates on NGINX 1.31.10 with Chromium 159, dual-certificate settings, three quick checks, and the round trip a large chain adds through a packet delay line | `sh run.sh` (needs the Ubuntu LTS images from `lab1x/lts/`) |
| `lab4x/` | The fair race on the pinned list; `run_kem.sh` times key exchange and SLH-DSA on the same core | `bash run.sh`, `bash run_dotnet.sh`, `bash run_kem.sh` |
| `lab5/` | JWT libraries on the newest release of each runtime and the LTS lines, in one script | `sh run.sh` |
| `lab9j/` | What each Java line (11, 17, 21, 25, 27) sends first over TLS on default settings | `bash run.sh` |
| `lab10/` | Package signatures: rpm on RPM-based distributions, apt on Debian and Ubuntu | `bash run_all.sh` |
| `lab11/` | Wi-Fi sign-in, every run, with EAP-TTLS added to the post-quantum and remote runs and a remote leaf-only run | `bash run_all.sh` |
| `lab12/` | Browser calls relayed through a TURN server, then the same under packet loss | `bash turn12.sh`, `bash turn12_loss.sh` |

Behind an HTTPS proxy, `lab5/run.sh` and `lab1x/lts/build_images.sh` pass `HTTPS_PROXY` to their containers; if the
proxy inspects TLS, set `PROXY_CA` to its CA file.
