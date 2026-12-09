#!/bin/bash
# DR site: copy the primary over TLS (pg_basebackup), then follow it as a streaming standby.
set -e
install -d -o postgres -g postgres /etc/pgtls
install -o postgres -g postgres -m 600 /certs/lab.key /etc/pgtls/lab.key
install -o postgres -g postgres -m 644 /certs/lab-chain.crt /etc/pgtls/lab.crt
if [ ! -s "$PGDATA/PG_VERSION" ]; then
  install -d -o postgres -g postgres -m 700 "$PGDATA"
  until gosu postgres pg_basebackup -d "host=db.wan.bank.test user=replicator password=lab6-repl-pass sslmode=verify-full sslrootcert=/certs/ca.crt" -D "$PGDATA" -R -X stream; do
    echo "waiting for primary"; sleep 3; rm -rf "$PGDATA"/*; done
fi
exec gosu postgres postgres -c ssl=on -c ssl_cert_file=/etc/pgtls/lab.crt -c ssl_key_file=/etc/pgtls/lab.key \
  -c hba_file=/etc/postgresql/pg_hba.conf -c listen_addresses='*' "$@"
