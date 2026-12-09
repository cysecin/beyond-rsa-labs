#!/bin/sh
# Go client fetches. Usage: gorun.sh <on|off> <reps> <control ip> <port> [proxy] -- <names...>
PQ=$1; REPS=$2; IP=$3; PORT=$4; PROXY=$5; shift 5; [ "$1" = "--" ] && shift
for n in "$@"; do i=0; while [ $i -lt $REPS ]; do i=$((i+1))
  if [ -n "$PROXY" ]; then /lab/tools/lab7 probe -url https://$n.lab.test:$PORT/ -pq $PQ -proxy $PROXY
  else /lab/tools/lab7 probe -url https://$n.lab.test:$PORT/ -pq $PQ -connect $IP:$PORT ${GO_TIMEOUT:+-timeout $GO_TIMEOUT}; fi
  sleep 0.1
done; done
