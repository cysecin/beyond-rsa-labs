#!/bin/bash
# Copy the TLS key with the permissions PostgreSQL insists on, then start the stock entrypoint.
install -d -o postgres -g postgres /etc/pgtls
install -o postgres -g postgres -m 600 /certs/lab.key /etc/pgtls/lab.key
install -o postgres -g postgres -m 644 /certs/lab-chain.crt /etc/pgtls/lab.crt
exec docker-entrypoint.sh postgres -c ssl=on -c ssl_cert_file=/etc/pgtls/lab.crt -c ssl_key_file=/etc/pgtls/lab.key \
  -c hba_file=/etc/postgresql/pg_hba.conf -c wal_level=replica -c max_wal_senders=5 -c listen_addresses='*' "$@"
