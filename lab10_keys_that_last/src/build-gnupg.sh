#!/bin/bash
# Builds GnuPG 2.5.24 (tag archive from the GitLab mirror of github.com/gpg/gnupg) inside l10-new (Ubuntu 26.10,
# libgcrypt 1.12.2, libgpg-error 1.61) into /opt/gnupg-2.5.24. A throwaway git repo and tag give configure its version.
set -e
rm -rf /build && mkdir -p /build && cp -r /src/g/gnupg-gnupg-2.5.24-* /build/gnupg && cd /build/gnupg
git init -q && git add -A && git -c user.email=lab@lab10.test -c user.name=lab commit -qm import && git tag gnupg-2.5.24
./autogen.sh --force >/dev/null
./configure --prefix=/opt/gnupg-2.5.24 --sysconfdir=/etc --enable-maintainer-mode --disable-doc --disable-ldap --disable-gnutls --disable-ntbtls \
  --disable-tpm2d --disable-scdaemon --disable-wks-tools >/build/configure.log 2>&1 || { tail -40 /build/configure.log; exit 1; }
make -j"$(nproc)" >/build/make.log 2>&1 || { tail -60 /build/make.log; exit 1; }
make install >/build/install.log 2>&1
/opt/gnupg-2.5.24/bin/gpg --version | head -12
