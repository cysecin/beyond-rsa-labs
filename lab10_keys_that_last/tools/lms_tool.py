#!/usr/bin/env python3
"""Lab 10, Phase C: LMS signer for the firmware test, using pyhsslms 2.0.1 (RFC 8554 reference code by Russ Housley).
  lms_tool.py genkey <name>        one-level HSS, LMS_SHA256_M32_H10 + LMOTS_SHA256_N32_W8 (1,024 signatures, ever)
  lms_tool.py sign <name> <file>   writes <file>.sig and moves the key's state on by one
  lms_tool.py verify <name> <file>
  lms_tool.py remaining <name>"""
import sys, os, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'src', 'pyhsslms_whl', 'x'))
import pyhsslms
cmd, name = sys.argv[1], sys.argv[2]
t = time.time()
if cmd == 'genkey':
    pyhsslms.HssLmsPrivateKey.genkey(name, levels=1, lms_type=pyhsslms.lms_sha256_m32_h10, lmots_type=pyhsslms.lmots_sha256_n32_w8)
    print('genkey,%.3f' % (time.time() - t))
elif cmd == 'sign':
    ok = pyhsslms.HssLmsPrivateKey(name).signFile(sys.argv[3]); print('sign,%.3f,%s' % (time.time() - t, ok))
elif cmd == 'verify':
    ok = pyhsslms.HssLmsPublicKey(name).verifyFile(sys.argv[3]); print('verify,%.3f,%s' % (time.time() - t, ok))
elif cmd == 'remaining':
    print(pyhsslms.HssLmsPrivateKey(name).hss_prv.remaining())
