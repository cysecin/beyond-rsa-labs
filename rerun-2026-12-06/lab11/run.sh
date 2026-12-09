#!/bin/bash
# Lab 11: company Wi-Fi and wired network sign-in (802.1X: EAP over RADIUS) against FreeRADIUS 3.2.11, read off the
# wire. eapol_test (wpa_supplicant 2.11) plays the device and the access point; one capture on the RADIUS network.
# Re-run 6 Dec 2026: every run again on this machine; EAP-TTLS added to the post-quantum and remote runs, EC-P256 to
# the remote run, and a new remote-leafonly run (devices that send their own certificate only, RADIUS 20 ms away).
# Usage: bash run.sh stock|server13|tls13x|tls13|pqcerts|leafonly|groupsexample|remote-stock|remote|remote-leafonly
#        (N logins per method and certificate, default 5)
set -u
cd "$(dirname "$0")"
RUN=${1:?run name}; N=${N:-5}
IMG_R=mirror.gcr.io/freeradius/freeradius-server:latest
IMG_C=lab11/eapol:1
OUT=$PWD/out/$RUN; rm -rf "$OUT"; mkdir -p "$OUT/logs"
SECRET=lab11-radius-secret
CLIENT_ENV=(); LEAF=0; RELAY=0; GEX=0; RADDR=172.29.21.10
case $RUN in
  stock)    RI=1; ALGS="RSA-2048"; METHODS="tls peap ttls"; TLSMAX=1.2; C13=0 ;;  # as shipped, both ends
  server13) RI=2; ALGS="RSA-2048"; METHODS="tls peap ttls"; TLSMAX=1.3; C13=0 ;;  # server setting only
  tls13x)   RI=3; ALGS="RSA-2048"; METHODS="tls peap ttls"; TLSMAX=1.3; C13=1      # control: TLS 1.3, X25519 only
            CLIENT_ENV=(-e OPENSSL_CONF=/lab/conf/openssl-x25519.cnf) ;;
  tls13)    RI=4; ALGS="RSA-2048"; METHODS="tls peap ttls"; TLSMAX=1.3; C13=1 ;;  # both settings
  pqcerts)  RI=5; ALGS="EC-P256 ML-DSA-44 ML-DSA-65 ML-DSA-87 SLH-DSA-SHA2-128s"; METHODS="tls peap ttls"; TLSMAX=1.3; C13=1 ;;
  leafonly) RI=6; ALGS="ML-DSA-44 ML-DSA-65 ML-DSA-87"; METHODS="tls"; TLSMAX=1.3; C13=1; LEAF=1 ;;  # device sends its own certificate only
  remote-stock) RI=7; ALGS="RSA-2048"; METHODS="tls peap ttls"; TLSMAX=1.2; C13=0; RELAY=1 ;;      # RADIUS 20 ms away
  groupsexample) RI=9; ALGS="RSA-2048"; METHODS="tls peap"; TLSMAX=1.3; C13=1; GEX=1 ;;  # server uses the file's example group_list
  remote)   RI=8; ALGS="RSA-2048 EC-P256 ML-DSA-44 ML-DSA-65 ML-DSA-87"; METHODS="tls peap ttls"; TLSMAX=1.3; C13=1; RELAY=1 ;;
  remote-leafonly) RI=10; ALGS="ML-DSA-44 ML-DSA-65 ML-DSA-87"; METHODS="tls"; TLSMAX=1.3; C13=1; LEAF=1; RELAY=1 ;;  # as leafonly, 20 ms away
  *) echo "unknown run $RUN"; exit 1 ;;
esac
log() { echo "[$(date -u +%H:%M:%S)] $*" | tee -a "$OUT/../run-$RUN.log"; }
: > "$OUT/../run-$RUN.log"

docker rm -f l11-radius l11-client l11-capture l11-relay >/dev/null 2>&1
docker network rm lab11 >/dev/null 2>&1
docker network create --subnet 172.29.21.0/24 -o com.docker.network.bridge.name=l11br lab11 >/dev/null
docker run -d --name l11-capture --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT:/cap" nicolaka/netshoot:latest \
  sh -c 'tcpdump -i l11br -s 0 -U -w /cap/radius.pcap udp 2>/cap/logs/tcpdump.log' >/dev/null
docker run -d --name l11-client --net lab11 --ip 172.29.21.20 -v "$PWD:/lab:ro" --entrypoint sleep $IMG_C infinity >/dev/null
if [ $RELAY = 1 ]; then
  docker run -d --name l11-relay --net lab11 --ip 172.29.21.30 -v "$PWD/relay.py:/relay.py:ro" --entrypoint python3 \
    python:3.15.2-slim -u /relay.py 0.010 >/dev/null
  RADDR=172.29.21.30
fi
sleep 2
echo "run,alg,method,i,mac,rc,seconds,result" > "$OUT/logins.csv"
log "$RUN: server TLS max $TLSMAX, device TLS 1.3 setting $C13, certificates: $ALGS; methods: $METHODS; $N logins each"

ai=0
for A in $ALGS; do
  ai=$((ai+1))
  CAF=root.crt; [ $LEAF = 1 ] && CAF=ca-bundle.pem   # leaf-only devices: the server holds the intermediate
  # The shipped eap module with our certificates; the settings runs change one line: tls_max_version.
  sed -e 's|^\(\s*\)private_key_password = whatever|\1#private_key_password = whatever|' \
      -e "s|^\(\s*\)private_key_file = \${certdir}/server.pem|\1private_key_file = /lab/certs/$A/server.key|" \
      -e "s|^\(\s*\)certificate_file = \${certdir}/server.pem|\1certificate_file = /lab/certs/$A/server-chain.pem|" \
      -e "s|^\(\s*\)ca_file = \${cadir}/ca.pem|\1ca_file = /lab/certs/$A/$CAF|" \
      -e 's|^\(\s*\)ca_path = ${cadir}|\1#ca_path = ${cadir}|' \
      -e "s|^\(\s*\)tls_max_version = \"1.2\"|\1tls_max_version = \"$TLSMAX\"|" \
      conf/eap.shipped > "$OUT/eap-$A"
  [ $GEX = 1 ] && sed -i "s|^\(\s*\)#\s*group_list = '|\1group_list = '|" "$OUT/eap-$A"
  # The device's one setting (wpa_supplicant keeps TLS 1.3 off for EAP unless phase1 turns it on).
  for M in $METHODS; do
    sed "s|/ALG/|/$A/|g" conf/eapol.$M > "$OUT/eapol-$M-$A.conf"
    [ $C13 = 1 ] && sed -i 's|^}$|\tphase1="tls_disable_tlsv1_3=0"\n}|' "$OUT/eapol-$M-$A.conf"
    [ $LEAF = 1 ] && sed -i 's|client-chain.pem|client.crt|' "$OUT/eapol-$M-$A.conf"
  done
  docker run -d --name l11-radius --net lab11 --ip 172.29.21.10 -v "$PWD/certs:/lab/certs:ro" \
    -v "$OUT/eap-$A:/etc/freeradius/mods-available/eap:ro" -v "$PWD/conf/clients.conf:/etc/freeradius/clients.conf:ro" \
    -v "$PWD/conf/authorize:/etc/freeradius/mods-config/files/authorize:ro" \
    -v "$PWD/conf/default:/etc/freeradius/sites-available/default:ro" $IMG_R -X >/dev/null
  ok=0
  for t in $(seq 1 60); do
    if docker logs l11-radius 2>&1 | grep -q "Ready to process requests"; then ok=1; break; fi
    [ "$(docker inspect -f '{{.State.Running}}' l11-radius 2>/dev/null)" = "true" ] || break
    sleep 0.5
  done
  if [ $ok = 0 ]; then
    docker logs l11-radius > "$OUT/logs/radius-$A.log" 2>&1; docker rm -f l11-radius >/dev/null
    log "  $A: server did not start: $(grep -iE 'error|fail|unknown' "$OUT/logs/radius-$A.log" | tail -3 | tr '\n' ' ')"
    for M in $METHODS; do echo "$RUN,$A,$M,0,,,,server did not start" >> "$OUT/logins.csv"; done
    continue
  fi
  mi=0
  for M in $METHODS; do
    mi=$((mi+1)); okn=0
    for i in $(seq 1 $N); do
      MAC=$(printf '02:%02x:%02x:%02x:00:%02x' $RI $ai $mi $i)
      t0=$(date +%s.%N)
      docker exec "${CLIENT_ENV[@]}" l11-client eapol_test -c "/lab/out/$RUN/eapol-$M-$A.conf" -a $RADDR -s $SECRET \
        -M "$MAC" -t 30 -r 0 > "$OUT/logs/client-$A-$M-$i.log" 2>&1
      rc=$?; t1=$(date +%s.%N)
      res=$(tail -1 "$OUT/logs/client-$A-$M-$i.log" | tr -d '\r')
      [ $rc = 0 ] && okn=$((okn+1))
      echo "$RUN,$A,$M,$i,$MAC,$rc,$(echo "$t1 - $t0" | bc),$res" >> "$OUT/logins.csv"
    done
    log "  $A $M: $okn of $N logins succeeded"
  done
  docker logs l11-radius > "$OUT/logs/radius-$A.log" 2>&1; docker rm -f l11-radius >/dev/null
done

sleep 1; docker stop l11-capture >/dev/null; docker rm l11-capture >/dev/null
{ echo "freeradius: $(docker run --rm --entrypoint sh $IMG_R -c 'freeradius -v | head -1; . /etc/os-release; echo $PRETTY_NAME; openssl version')"
  echo "eapol_test: $(docker run --rm --entrypoint sh $IMG_C -c 'eapol_test -v 2>&1 | head -1; dpkg-query -W -f "\${Version}" eapoltest; echo; . /etc/os-release; echo $PRETTY_NAME; dpkg-query -W -f "libssl3t64 \${Version}" libssl3t64')"
  echo "images: $(docker image inspect -f '{{index .RepoDigests 0}}' $IMG_R) ; $IMG_C $(docker image inspect -f '{{.Id}}' $IMG_C) (built locally)"
  echo "host: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'), $(nproc) CPUs, kernel $(uname -r)"
} | tr '\n' ' ' > "$OUT/versions.txt"; echo >> "$OUT/versions.txt"
[ $RELAY = 1 ] && { docker logs l11-relay > "$OUT/logs/relay.log" 2>&1; docker rm -f l11-relay >/dev/null; }
docker rm -f l11-client >/dev/null; docker network rm lab11 >/dev/null
log "$RUN: done; $(grep -c ',0,[0-9.]*,SUCCESS' "$OUT/logins.csv") of $(($(wc -l < "$OUT/logins.csv")-1)) logins succeeded"
