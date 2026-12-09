FROM mirror.gcr.io/library/ubuntu:24.04
COPY debs/*.deb /tmp/debs/
# cron, logrotate and systemd only rotate logs on a real host; the lab runs squid in the foreground
RUN cd /tmp/debs && rm -f systemd_* libsystemd-shared_* cron_* cron-daemon-common_* logrotate_* libpopt0_* \
 && DEBIAN_FRONTEND=noninteractive dpkg -i --force-depends *.deb > /tmp/dpkg.log 2>&1; \
    DEBIAN_FRONTEND=noninteractive dpkg -i --force-depends *.deb >> /tmp/dpkg.log 2>&1; \
    cd / && rm -rf /tmp/debs && squid -v | head -1
