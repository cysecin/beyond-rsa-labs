"""Lab 6 hospital path: a partner across the WAN (a health information exchange) pulls the patient's record from the
hospital's FHIR server over HTTPS, as a FHIR client does. Python urllib on OpenSSL 3.5.9."""
import json, os, ssl, time, urllib.request

BASE = os.environ.get("FHIR_BASE", "https://hapi.wan.hospital.test:8443/fhir")
ctx = ssl.create_default_context(cafile="/certs/ca.crt")


def get(path):
    req = urllib.request.Request(f"{BASE}/{path}", headers={"Accept": "application/fhir+json"})
    with urllib.request.urlopen(req, context=ctx, timeout=30) as r:
        return json.load(r)


t0 = time.time()
out = {"base": BASE}
try:
    p = get("Patient/p1")
    out["patient"] = " ".join(p["name"][0].get("given", [])) + " " + p["name"][0].get("family", "")
    b = get("Observation?subject=Patient/p1")
    out["observations"] = b.get("total", len(b.get("entry", [])))
except Exception as e:
    out["error"] = str(e)
out["seconds"] = round(time.time() - t0, 2)
print(json.dumps(out))
