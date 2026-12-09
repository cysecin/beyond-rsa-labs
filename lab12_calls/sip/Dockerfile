# Lab 12 SIP servers from Ubuntu 26.04's own packages (OpenSSL 3.5): Kamailio and Asterisk.
FROM mirror.gcr.io/library/ubuntu:26.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      kamailio kamailio-tls-modules asterisk openssl ca-certificates && rm -rf /var/lib/apt/lists/*
