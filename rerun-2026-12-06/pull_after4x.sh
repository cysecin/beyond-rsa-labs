#!/bin/sh
# After Lab 4x (it benchmarks alone): pull the images Labs 10, 11 and 12 need, newest on 6 Dec 2026, and print versions.
p(){ docker pull -q "$1" >/dev/null 2>&1 && echo "ok   $1" || echo "FAIL $1"; }
for i in library/fedora:44 library/fedora:45 rockylinux/rockylinux:9 rockylinux/rockylinux:10 library/almalinux:9 \
         library/almalinux:10 library/ubuntu:22.04 library/ubuntu:24.04 library/ubuntu:26.04 library/ubuntu:26.10 \
         library/debian:bookworm library/debian:trixie freeradius/freeradius-server:latest coturn/coturn:latest; do
  p mirror.gcr.io/$i; done
echo "freeradius: $(docker run --rm --entrypoint sh mirror.gcr.io/freeradius/freeradius-server:latest -c 'freeradius -v | head -1')"
echo "coturn: $(docker run --rm --entrypoint turnserver mirror.gcr.io/coturn/coturn:latest --version 2>&1 | head -1)"
for i in fedora:44 fedora:45 almalinux:9 almalinux:10 ubuntu:26.10; do
  echo "$i: $(docker run --rm mirror.gcr.io/library/$i sh -c '. /etc/os-release; echo $PRETTY_NAME')"; done
for i in 9 10; do echo "rocky $i: $(docker run --rm mirror.gcr.io/rockylinux/rockylinux:$i sh -c '. /etc/os-release; echo $PRETTY_NAME')"; done
df -h / | tail -1
