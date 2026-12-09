#!/bin/bash
# Lab 10 re-run (6 Dec 2026), package signatures only (Phase B): rpm on RPM-based distributions
# (AlmaLinux and Rocky Linux 9 and 10, Fedora 44 and 45), and apt (B2) on Ubuntu
# 22.04, 24.04 and 26.04 LTS, Debian 12 and 13, and Ubuntu 26.10 (each the stock image). Phases A (backups) and C (firmware) are unchanged.
# Needs the l10-new image (images/Dockerfile.new). Usage: bash run_all.sh   Output: out/B, out/B2
set -eu
cd "$(dirname "$0")"
H=mirror.gcr.io/library
RPM_MACHINES="$H/almalinux:9:almalinux9 mirror.gcr.io/rockylinux/rockylinux:9:rocky9 $H/almalinux:10:almalinux10
  mirror.gcr.io/rockylinux/rockylinux:10:rocky10 $H/fedora:44:fedora44 $H/fedora:45:fedora45"
APT_MACHINES="$H/ubuntu:22.04:ubuntu22.04 $H/ubuntu:24.04:ubuntu24.04 $H/ubuntu:26.04:ubuntu26.04
  $H/debian:bookworm:debian12 $H/debian:trixie:debian13 $H/ubuntu:26.10:ubuntu26.10"
echo "start: $(date -u +%H:%M:%SZ)"
mkdir -p out
: > out/versions.txt
img() { echo "${1%:*}"; }; lab() { echo "${1##*:}"; }
docker run --rm -v "$PWD:/lab" l10-new bash /lab/runB_rpm_make.sh
for m in $RPM_MACHINES; do i=$(img $m); l=$(lab $m)
  if ! docker image inspect $i >/dev/null 2>&1; then echo "skip $l: no image $i" | tee -a out/versions.txt; continue; fi
  docker run --rm -v "$PWD:/lab" $i bash /lab/runB_rpm_check.sh $l
  docker run --rm -v "$PWD:/lab" $i bash /lab/runB_rpm_levels.sh $l
  echo "$l: $(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{else}}{{.Id}}{{end}}' $i) ; $(docker run --rm $i sh -c '. /etc/os-release; echo $PRETTY_NAME; rpm --version')" | tr '\n' ' ' >> out/versions.txt; echo >> out/versions.txt
done
docker run --rm -v "$PWD:/lab" l10-new bash /lab/runB_apt_make.sh
for m in $APT_MACHINES; do i=$(img $m); l=$(lab $m)
  if ! docker image inspect $i >/dev/null 2>&1; then echo "skip $l: no image $i" | tee -a out/versions.txt; continue; fi
  docker run --rm -v "$PWD:/lab" $i bash /lab/runB_apt_check.sh $l
  echo "$l: $(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{else}}{{.Id}}{{end}}' $i)" >> out/versions.txt
done
echo "make image l10-new: $(docker run --rm l10-new sh -c 'sq version 2>&1 | head -2 | tr "\n" " "; rpm --version; dpkg-deb --version | head -1')" >> out/versions.txt
echo "host: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'), $(nproc) CPUs, kernel $(uname -r), Docker $(docker version -f '{{.Server.Version}}')" >> out/versions.txt
echo "end: $(date -u +%H:%M:%SZ)"
