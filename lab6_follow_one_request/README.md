# Lab 6: follow one request through a reference stack

Three open-source reference stacks in Docker Compose, each captured on every network segment while one session runs
through it, so the key exchange of every link can be read off the wire:

- payments, 30 containers (this folder),
- plant control for water and power, 20 containers ([`plant/`](plant/)),
- clinical, 14 containers ([`hospital/`](hospital/)).

They are reference stacks built from open-source software, not any organization's systems. Each runs three ways:
stock, with documented settings that turn on post-quantum key exchange where a product has one, and on newer
releases.

## Run it (Linux with Docker; about 3 minutes per run plus image pulls)

```sh
bash gen_certs.sh            # lab-only CA and server certificates in certs/
mkdir -p conf/ssh && ssh-keygen -q -t ed25519 -N "" -f conf/ssh/admin_ed25519   # lab-only SSH key
bash pull.sh                 # stock images
bash build.sh                # Caddy with Coraza, the Go and Java apps, wireguard-go, Python wheels, into build/
bash run.sh stock
bash run.sh settings         # adds compose.settings.yml and run-settings.env
bash pull-upgrades.sh        # newer releases, plus Keycloak and Kafka rebuilt on JDK 25 (build/upgrades/)
bash run.sh upgrades         # compose.upgrades.yml: the settings run on the newer images
```

Each run starts the stack, taps every segment, runs the session, and saves captures, logs and versions to
`out/<run>/`. Behind an HTTPS proxy, `build.sh` passes `HTTPS_PROXY` and `NO_PROXY` through; if the proxy inspects
TLS, set `PROXY_CA` to its CA file.

Passwords, secrets and keys in `conf/` are throwaway test values for this lab only.
