# Lab 6 plant path: one Python image for the field devices, the SCADA poller, the sensors and the historian collector.
# Python 3.13 on Debian (OpenSSL 3.5.9). The OT stacks come as wheels: pymodbus 3.16.3, c104 2.2.1 (lib60870 on
# Mbed TLS), pyiec61850-ng 1.6.1 (libiec61850 on Mbed TLS 3.6.0), asyncua 2.1.0, paho-mqtt 2.2.0, pg8000 1.31.8.
FROM python:3.13-slim
COPY wheels /wheels
RUN pip install --no-index --find-links /wheels pymodbus c104 pyiec61850-ng asyncua paho-mqtt pg8000 && rm -rf /wheels
WORKDIR /apps
