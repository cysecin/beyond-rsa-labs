"""Lab 6 hospital path: a lab analyzer sends results as HL7 v2.5.1 ORU^R01 messages over MLLP to the integration
engine (Mirth Connect, port 6661). MLLP has no encryption of its own, and the open-source Mirth offers none for it.
Every name and number is made up."""
import datetime, json, os, socket, time

MIRTH = os.environ.get("MIRTH", "mirth.devices.hospital.test")
SECONDS = int(os.environ.get("SESSION_SECONDS", "45"))
RESULTS = [("2823-3", "Potassium [Moles/volume] in Serum or Plasma", "4.1", "mmol/L", "3.5-5.1"),
           ("2951-2", "Sodium [Moles/volume] in Serum or Plasma", "139", "mmol/L", "136-145"),
           ("2345-7", "Glucose [Mass/volume] in Serum or Plasma", "96", "mg/dL", "70-99")]


def oru(n, code, name, value, unit, ref):
    ts = datetime.datetime.now().strftime("%Y%m%d%H%M%S")
    seg = [f"MSH|^~\\&|ANALYZER|LAB|MIRTH|HOSPITAL|{ts}||ORU^R01^ORU_R01|LAB{n:04d}|P|2.5.1",
           "PID|1||p1^^^HOSPITAL^MR||Patient^Test||19700101|F",
           f"OBR|1||ORD{n:04d}|{code}^{name}^LN|||{ts}",
           f"OBX|1|NM|{code}^{name}^LN||{value}|{unit}|{ref}|N|||F|||{ts}"]
    return ("\r".join(seg) + "\r").encode()


def main():
    t0, out = time.time(), {"mirth": MIRTH, "sent": 0, "acks": []}
    s = socket.create_connection((MIRTH, 6661), timeout=30)
    for n, r in enumerate(RESULTS, 1):
        s.sendall(b"\x0b" + oru(n, *r) + b"\x1c\r")
        buf = b""
        while not buf.endswith(b"\x1c\r"):
            buf += s.recv(4096)
        msa = next((x for x in buf.strip(b"\x0b\x1c\r").split(b"\r") if x.startswith(b"MSA")), b"")
        out["sent"] += 1
        out["acks"].append(msa.decode(errors="replace"))
        time.sleep(max(0, SECONDS / len(RESULTS) - 1))
    s.close()
    out["seconds"] = round(time.time() - t0, 2)
    print(json.dumps(out))


if __name__ == "__main__":
    main()
