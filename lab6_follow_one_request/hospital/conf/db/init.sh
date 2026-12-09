#!/bin/bash
# Lab 6 hospital: the records database for HAPI FHIR, and the replication user for the DR site. Test-only passwords.
set -e
psql -v ON_ERROR_STOP=1 -U postgres <<SQL
CREATE USER hapi PASSWORD 'lab6-hapi-db-pass';
CREATE DATABASE hapi OWNER hapi;
CREATE USER replicator REPLICATION PASSWORD 'lab6-hosp-repl-pass';
SQL
