# Lab 6 hospital path: one Python image for the CT scanner (modality), the lab analyzer and the WAN partner.
# Python 3.13 on Debian (OpenSSL 3.5.9); pynetdicom 3.0.4 and pydicom 3.0.2 come as wheels (downloaded into wheels/).
FROM python:3.13-slim
COPY wheels /wheels
RUN pip install --no-index --find-links /wheels pynetdicom pydicom && rm -rf /wheels
WORKDIR /apps
