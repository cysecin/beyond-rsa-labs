#!/bin/sh
# Builds one image per supported LTS distribution with that release's own nginx and Apache packages (and openssl).
# Behind an HTTPS proxy, set HTTPS_PROXY (and PROXY_CA if the proxy inspects TLS): the Debian and AlmaLinux builds
# then fetch through it. Each image records its exact package versions in out/version_<distro>.txt.
set -u
cd "$(dirname "$0")"; L="$PWD"; mkdir -p out
P=${HTTPS_PROXY:-}; CAV=${PROXY_CA:+-v $PROXY_CA:/ca.crt:ro}
build() { d=$1; img=$2; mode=$3
  docker rm -f b-$d >/dev/null 2>&1
  case $mode in
    ubuntu) docker run --name b-$d -v "$L":/lts mirror.gcr.io/library/$img sh -c '
      export DEBIAN_FRONTEND=noninteractive; apt-get update -qq >/dev/null && apt-get install -y -qq --no-install-recommends nginx apache2 openssl >/dev/null && sh /lts/record.sh '$d ;;
    debian) docker run --name b-$d --network host -e P="$P" $CAV -v "$L":/lts mirror.gcr.io/library/$img sh -c '
      if [ -n "$P" ]; then sed -i "s#http://#https://#g" /etc/apt/sources.list.d/debian.sources /etc/apt/sources.list 2>/dev/null
        { echo "Acquire::https::Proxy \"$P\";"; [ -f /ca.crt ] && echo "Acquire::https::CaInfo \"/ca.crt\";"; } > /etc/apt/apt.conf.d/99proxy; fi
      export DEBIAN_FRONTEND=noninteractive; apt-get update -qq >/dev/null && apt-get install -y -qq --no-install-recommends nginx apache2 openssl >/dev/null && rm -f /etc/apt/apt.conf.d/99proxy && sh /lts/record.sh '$d ;;
    rhel) docker run --name b-$d --network host -e P="$P" $CAV -v "$L":/lts mirror.gcr.io/library/$img sh -c '
      dnf -y -q ${P:+--setopt=proxy=$P} $([ -f /ca.crt ] && echo --setopt=sslcacert=/ca.crt) install nginx httpd mod_ssl openssl >/dev/null && sh /lts/record.sh '$d ;;
  esac
  if [ $? = 0 ]; then docker commit b-$d lts/$d:1 >/dev/null && echo "built $d"; else echo "FAILED $d"; docker logs --tail 5 b-$d; fi
  docker rm -f b-$d >/dev/null 2>&1
}
build ubuntu2204 ubuntu:22.04 ubuntu & build ubuntu2404 ubuntu:24.04 ubuntu & build ubuntu2604 ubuntu:26.04 ubuntu &
build debian12 debian:bookworm debian & build debian13 debian:trixie debian &
build alma9 almalinux:9 rhel & build alma10 almalinux:10 rhel &
wait
