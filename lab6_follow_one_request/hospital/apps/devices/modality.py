"""Lab 6 hospital path: a CT scanner (the modality) sends a small synthetic series to the PACS with DICOM C-STORE over
DICOM TLS (port 4242; DICOM PS3.15 Annex B). pynetdicom 3.0 on Python's ssl module (OpenSSL 3.5.9 in this image).
Every name and number in the images is made up."""
import datetime, json, os, ssl, sys, time
from array import array
from pydicom.dataset import Dataset, FileMetaDataset
from pydicom.uid import CTImageStorage, ExplicitVRLittleEndian, ImplicitVRLittleEndian, generate_uid
from pynetdicom import AE

PACS = os.environ.get("PACS", "pacs.devices.hospital.test")
N = int(os.environ.get("IMAGES", "5"))
today = datetime.date.today().strftime("%Y%m%d")
study, series = generate_uid(), generate_uid()


def ct_image(i, size=256):
    """One 256 x 256 slice of a made-up phantom: a bright disc whose radius changes from slice to slice."""
    px = array("H")
    r2 = (60 + 8 * i) ** 2
    for y in range(size):
        for x in range(size):
            d2 = (x - size // 2) ** 2 + (y - size // 2) ** 2
            px.append(1200 if d2 < r2 else 200 + (x + y) % 64)
    meta = FileMetaDataset()
    meta.MediaStorageSOPClassUID = CTImageStorage
    meta.MediaStorageSOPInstanceUID = generate_uid()
    meta.TransferSyntaxUID = ExplicitVRLittleEndian
    ds = Dataset()
    ds.file_meta = meta
    ds.SOPClassUID, ds.SOPInstanceUID = CTImageStorage, meta.MediaStorageSOPInstanceUID
    ds.PatientID, ds.PatientName, ds.PatientBirthDate, ds.PatientSex = "p1", "Test^Patient", "19700101", "F"
    ds.StudyInstanceUID, ds.SeriesInstanceUID = study, series
    ds.StudyDate = ds.SeriesDate = today
    ds.StudyID, ds.SeriesNumber, ds.InstanceNumber = "1", 1, i + 1
    ds.Modality, ds.StudyDescription, ds.SeriesDescription = "CT", "CT HEAD (lab test)", "Axial"
    ds.AccessionNumber = "ACC0001"
    ds.Rows = ds.Columns = size
    ds.SamplesPerPixel, ds.PhotometricInterpretation = 1, "MONOCHROME2"
    ds.BitsAllocated, ds.BitsStored, ds.HighBit, ds.PixelRepresentation = 16, 12, 11, 0
    ds.WindowCenter, ds.WindowWidth = 700, 1400
    ds.PixelData = px.tobytes()
    return ds


def main():
    ctx = ssl.create_default_context(ssl.Purpose.SERVER_AUTH, cafile="/certs/ca.crt")
    ae = AE(ae_title="CT01")
    ae.add_requested_context(CTImageStorage, [ExplicitVRLittleEndian, ImplicitVRLittleEndian])
    t0 = time.time()
    res = {"pacs": PACS, "images": N, "stored": 0, "statuses": []}
    assoc = ae.associate(PACS, 4242, ae_title="PACS", tls_args=(ctx, PACS))
    if not assoc.is_established:
        res["error"] = "association failed"
    else:
        for i in range(N):
            st = assoc.send_c_store(ct_image(i))
            code = getattr(st, "Status", None)
            res["statuses"].append(code)
            res["stored"] += code == 0x0000
        assoc.release()
    res["seconds"] = round(time.time() - t0, 2)
    print(json.dumps(res))
    sys.exit(0 if res["stored"] == N else 1)


if __name__ == "__main__":
    main()
