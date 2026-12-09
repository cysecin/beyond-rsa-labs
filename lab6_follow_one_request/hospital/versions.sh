#!/bin/bash
# Lab 6 hospital: what actually ran (read from the running containers).
x(){ docker exec "$1" sh -c "$2" 2>/dev/null | head -${3:-1}; }
echo "keycloak: $(x hp-keycloak 'cat /opt/keycloak/version.txt 2>/dev/null || ls /opt/keycloak/lib/lib/main | grep -m1 keycloak-core') java $(x hp-keycloak 'java -version 2>&1 | head -1')"
echo "hapi: $(docker exec hp-portal node -e "fetch('https://hapi.apps.hospital.test:8443/fhir/metadata').then(r=>r.json()).then(j=>console.log(j.software.name, j.software.version))" 2>&1 | head -1) java $(docker exec hp-hapi java -version 2>&1 | head -1)"
echo "ms fhir server: $(docker exec hp-portal node -e "fetch('https://fhir.apps.hospital.test:8443/metadata').then(r=>r.json()).then(j=>console.log(j.software.name, j.software.version))" 2>&1 | head -1) dotnet $(docker exec hp-fhir printenv DOTNET_VERSION 2>/dev/null)"
echo "sql server: $(docker inspect hp-sql --format "{{.Config.Image}}") $(docker exec hp-sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P Lab6-hospital-sa-Pass1 -C -h -1 -Q 'SET NOCOUNT ON; SELECT @@VERSION' 2>/dev/null | head -1 | tr -s ' ') os $(x hp-sql '. /etc/os-release; echo $PRETTY_NAME') openssl $(x hp-sql 'openssl version')"
echo "orthanc pacs: $(x hp-pacs 'Orthanc --version | head -1') $(x hp-pacs 'openssl version') $(x hp-pacs '. /etc/os-release; echo $PRETTY_NAME')"
echo "orthanc telerad: $(x hp-telerad 'Orthanc --version | head -1') $(x hp-telerad 'openssl version') $(x hp-telerad '. /etc/os-release; echo $PRETTY_NAME')"
echo "mirth: $(x hp-mirth 'grep ^version /opt/connect/conf/mirth.properties') java $(x hp-mirth 'java -version 2>&1 | head -1')"
echo "postgresql: $(x hp-hapi-db 'postgres --version') ssl_groups $(x hp-hapi-db "psql -U postgres -Atc 'show ssl_groups'") openssl $(x hp-hapi-db 'openssl version')"
echo "portal node: $(x hp-portal 'node -p "process.version+\" openssl \"+process.versions.openssl"')"
echo "python devices: $(x hp-modality 'python -c "import ssl,sys,pynetdicom,pydicom;print(sys.version.split()[0], ssl.OPENSSL_VERSION, \"pynetdicom\", pynetdicom.__version__, \"pydicom\", pydicom.__version__)"')"
echo "playwright chromium: $(x hp-clinician 'ls -d /ms-playwright/chromium-* | head -1')"
