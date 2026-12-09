# Lab 10: keys that last

Data that has to stay safe for years: post-quantum backups with age and OpenPGP (GnuPG and Sequoia), rpm package
signatures on seven Linux machines, and LMS firmware signatures checked with Mbed TLS.

| Path | What it is |
|---|---|
| `images/` | Dockerfiles for the three Ubuntu images: `l10-new` (Ubuntu 26.10 with sq, rpm 6.1, Mbed TLS 3.6.7 and what GnuPG needs to build), `l10-u2604`, `l10-u2404`. Fedora 44 and 42, AlmaLinux 10 and 9 are stock images |
| `runA_age.sh`, `runA_age2.sh`, `runA_age3.sh` | Phase A1, age: keys, files, the version matrix, the plugin route, 1 GiB timing, each Ubuntu release's own age |
| `runA_pgp_make.sh`, `runA_pgp_open.sh` | Phase A2, OpenPGP: the keys and backups, then the restore on each machine |
| `runB_rpm_make.sh`, `runB_rpm_check.sh`, `runB_rpm_levels.sh`, `pkg/lab10-hello.spec` | Phase B, rpm: build and sign, install on each machine, and the enforcement levels |
| `runC_fw.sh`, `runC_fw_old.sh`, `tools/lms_tool.py`, `tools/lmsverify.c` | Phase C, firmware: LMS key, signature and its state counter; the check with each Mbed TLS |
| `tools/ttyrun.py` | Types the lab passphrase on a pseudo-terminal, read from an environment variable, and prints `<passphrase>` in its place |
| `src/build-gnupg.sh` | Builds GnuPG 2.5.24 into `opt/` (no smartcard daemon, LDAP or TPM support) |

No keys of any kind are here, public or secret, and no encrypted backups, signed packages or firmware images. The
scripts make fresh ones on each run. The lab passphrase is random per run, lives only in the shell and the
containers' environment, and is never written to a file.

## Needs

A Linux host with Docker and about 4 GB of disk for images. Network access to Docker Hub or its mirror
(`mirror.gcr.io`), the Ubuntu archive, the Go module proxy, PyPI and GitLab.

## Run order, from this folder

```sh
mkdir -p bin opt data src/g src/pyhsslms_whl

# 1. Images
docker build -t l10-new   -f images/Dockerfile.new   images
docker build -t l10-u2604 -f images/Dockerfile.u2604 images
docker build -t l10-u2404 -f images/Dockerfile.u2404 images
for i in fedora:44 fedora:42 almalinux:10 almalinux:9 ubuntu:26.04 ubuntu:24.04; do docker pull mirror.gcr.io/library/$i; done

# 2. age 1.1.1 to 1.4.0 and age-plugin-pq, static builds with Go 1.27
docker run --rm --network host -v $PWD/bin:/out -e CGO_ENABLED=0 -e GOFLAGS=-trimpath mirror.gcr.io/library/golang:1.27 bash -c '
for v in v1.1.1 v1.2.1 v1.3.1 v1.3.2 v1.4.0; do d=/out/age-$v; mkdir -p $d
  GOBIN=$d go install -ldflags "-X main.Version=$v" filippo.io/age/cmd/...@$v; done
mkdir -p /out/plugin-v1.4.0; GOBIN=/out/plugin-v1.4.0 go install filippo.io/age/extra/age-plugin-pq@v1.4.0'

# 3. GnuPG 2.5.24: GitLab mirror of the gnupg-2.5.24 tag (commit 66dfde9fddd4f928ab25e132221a9a517f06cc7d).
#    GitLab makes this archive on request, so its checksum can change.
curl -L -o src/gnupg-2.5.24.tar.gz 'https://gitlab.com/api/v4/projects/freedesktop-sdk%2Fmirrors%2Fgithub%2Fgpg%2Fgnupg/repository/archive.tar.gz?sha=gnupg-2.5.24'
tar -xzf src/gnupg-2.5.24.tar.gz -C src/g
docker run --rm -v $PWD/src:/src -v $PWD/opt:/opt l10-new /src/build-gnupg.sh

# 4. pyhsslms 2.0.1, the LMS reference code
curl -L -o src/pyhsslms_whl/pyhsslms-2.0.1-py3-none-any.whl \
  https://files.pythonhosted.org/packages/b8/b9/8de6e8475eda4982c368e742795bbd78d18d9f59fafaed86c3a04e2265bc/pyhsslms-2.0.1-py3-none-any.whl
echo "78e596b09f7c034788d99951595ff8f5c2f88e5a76a5904af7b837ef71f56219  src/pyhsslms_whl/pyhsslms-2.0.1-py3-none-any.whl" | sha256sum -c
python3 -m zipfile -e src/pyhsslms_whl/pyhsslms-2.0.1-py3-none-any.whl src/pyhsslms_whl/x

# 5. Phase A1, age. One random lab passphrase, kept in this shell only.
P="$(head -c 18 /dev/urandom | base64)"
docker run --rm -v $PWD:/lab l10-new /lab/runA_age.sh
docker run --rm -e LABPASS="$P" -v $PWD:/lab l10-new /lab/runA_age2.sh
docker run --rm -e LABPASS="$P" -v $PWD:/lab -w /lab l10-new bash -c \
  'python3 tools/ttyrun.py LABPASS bin/age-v1.4.0/age -p -o out/A/age/files/passphrase.age data/backup-1MiB.bin >/dev/null'
for x in l10-u2404:ubuntu24.04 l10-u2604:ubuntu26.04 l10-new:ubuntu26.10; do
  docker run --rm -e LABPASS="$P" -v $PWD:/lab ${x%%:*} /lab/runA_age3.sh ${x#*:}; done

# 6. Phase A2, OpenPGP
export LABPASS="$P"
docker run --rm -e LABPASS -v $PWD:/lab -v $PWD/opt:/opt l10-new /lab/runA_pgp_make.sh
docker run --rm -e LABPASS -v $PWD:/lab -v $PWD/opt:/opt l10-new /lab/runA_pgp_open.sh ubuntu26.10
docker run --rm -e LABPASS -v $PWD:/lab l10-u2604 /lab/runA_pgp_open.sh ubuntu26.04
docker run --rm -e LABPASS -v $PWD:/lab l10-u2404 /lab/runA_pgp_open.sh ubuntu24.04
docker run --rm -e LABPASS -v $PWD:/lab mirror.gcr.io/library/fedora:44 /lab/runA_pgp_open.sh fedora44
docker run --rm -e LABPASS -v $PWD:/lab mirror.gcr.io/library/almalinux:9 /lab/runA_pgp_open.sh almalinux9
unset LABPASS P

# 7. Phase B, rpm
docker run --rm -v $PWD:/lab l10-new /lab/runB_rpm_make.sh
for m in "l10-new ubuntu26.10" "l10-u2604 ubuntu26.04" "l10-u2404 ubuntu24.04" "mirror.gcr.io/library/fedora:44 fedora44" \
         "mirror.gcr.io/library/fedora:42 fedora42" "mirror.gcr.io/library/almalinux:10 almalinux10" "mirror.gcr.io/library/almalinux:9 almalinux9"; do
  set -- $m
  docker run --rm -v $PWD:/lab $1 /lab/runB_rpm_check.sh $2
  docker run --rm -v $PWD:/lab $1 bash /lab/runB_rpm_levels.sh $2
done

# 8. Phase C, firmware
docker run --rm -v $PWD:/lab l10-new /lab/runC_fw.sh
docker run --rm --network host -v $PWD:/lab mirror.gcr.io/library/ubuntu:26.04 bash /lab/runC_fw_old.sh ubuntu26.04
docker run --rm --network host -v $PWD:/lab mirror.gcr.io/library/ubuntu:24.04 bash /lab/runC_fw_old.sh ubuntu24.04
```

Output lands in `out/A`, `out/B` and `out/C`, with every tool version in `out/versions.txt`. Before sharing a run,
delete `out/A/age/keys`, `out/A/age/files`, `out/A/age/plugin/pq.plugin-identity`, `out/A/pgp/keys`,
`out/A/pgp/msgs`, `out/B/keys`, `out/B/pkgs`, `out/C/keys`, `out/C/img`, `bin`, `opt`, `data` and `src/g`.
