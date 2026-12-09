"""Lab 6 plant: a substation RTU, IEC 60870-5-104 server (c104 2.2.1, lib60870 on Mbed TLS 3.6).
IEC104=tls   IEC 104 over TLS on 19998 (IEC 62351-3), mutual TLS
IEC104=plain plain IEC 104 on 2404 (most installed RTUs; also the inside of the "wrap it" run)
Point 11 (M_ME_NC_1, float): feeder current in A."""
import c104, math, os, time
TLS = os.environ.get("IEC104", "tls") == "tls"
if TLS:
    t = c104.TransportSecurity(validate=True, only_known=False)
    t.set_certificate(cert="/certs/plant-chain.crt", key="/certs/plant.key")
    t.set_ca_certificate(cert="/certs/ca.crt")
    t.set_version(min=c104.TlsVersion.TLS_1_2, max=c104.TlsVersion.TLS_1_3)
    s = c104.Server(ip="0.0.0.0", port=19998, transport_security=t)
else:
    s = c104.Server(ip="0.0.0.0", port=2404)
st = s.add_station(common_address=47)
p = st.add_point(io_address=11, type=c104.Type.M_ME_NC_1)
s.start()
print(f"rtu up: iec104 {'tls on 19998' if TLS else 'plain on 2404'}", flush=True)
t0 = time.time()
while True:
    p.value = round(212 + 15 * math.sin((time.time() - t0) / 25), 1)
    time.sleep(1)
