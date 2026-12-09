"""Lab 6 plant: a protection relay, IEC 61850 MMS server (libiec61850 1.6.1 on Mbed TLS 3.6.0, via pyiec61850-ng).
MMS=tls on 3782 (IEC 62351-4 / -3 profile, mutual TLS) or MMS=plain on 102. Data: relayPROT/MMXU1.TotW.mag.f (kW)."""
import math, os, time
from pyiec61850 import pyiec61850 as iec
TLS = os.environ.get("MMS", "tls") == "tls"
model = iec.IedModel_create("relay")
ld = iec.LogicalDevice_create("PROT", model)
lln0 = iec.LogicalNode_create("LLN0", ld)
iec.CDC_ENS_create("Mod", iec.toModelNode(lln0), 0)
mmxu = iec.LogicalNode_create("MMXU1", ld)
iec.CDC_MV_create("TotW", iec.toModelNode(mmxu), 0, False)
magf = iec.toDataAttribute(iec.IedModel_getModelNodeByObjectReference(model, "relayPROT/MMXU1.TotW.mag.f"))
if TLS:
    tls = iec.TLSConfiguration_create()
    iec.TLSConfiguration_setOwnCertificateFromFile(tls, "/certs/plant.crt")
    iec.TLSConfiguration_setOwnKeyFromFile(tls, "/certs/plant.key", None)
    iec.TLSConfiguration_addCACertificateFromFile(tls, "/certs/ca.crt")
    iec.TLSConfiguration_setChainValidation(tls, True)
    iec.TLSConfiguration_setAllowOnlyKnownCertificates(tls, False)
    iec.TLSConfiguration_setMinTlsVersion(tls, iec.TLS_VERSION_TLS_1_2)
    iec.TLSConfiguration_setMaxTlsVersion(tls, iec.TLS_VERSION_TLS_1_3)
    srv = iec.IedServer_createWithTlsSupport(model, tls)
    port = 3782
else:
    srv = iec.IedServer_create(model)
    port = 102
iec.IedServer_start(srv, port)
print(f"relay up: mms {'tls' if TLS else 'plain'} on {port}, running={iec.IedServer_isRunning(srv)}", flush=True)
t0 = time.time()
while True:
    iec.IedServer_lockDataModel(srv)
    iec.IedServer_updateFloatAttributeValue(srv, magf, 3800 + 250 * math.sin((time.time() - t0) / 15))
    iec.IedServer_unlockDataModel(srv)
    time.sleep(1)
