# Lab #5 (Python 3.13): can each JWT library verify the ML-DSA-65 token? The ES256 token is the control, and a
# copy of the ML-DSA-65 token with one signature byte changed must be REJECTED (proves a "verified" is real).
import json, sys, csv, platform, warnings, importlib.metadata as md
warnings.filterwarnings('ignore')
K = lambda a: dict(tok=open(f'keys/{a}.jwt').read().strip(), pem=open(f'keys/{a}.pub.pem', 'rb').read(),
                   jwk=json.load(open(f'keys/{a}.pub.jwk.json')))
def tamper(tok):
    h, p, s = tok.split('.'); i = len(s) // 2
    return '.'.join([h, p, s[:i] + ('A' if s[i] != 'A' else 'B') + s[i + 1:]])
AUD = 's6BhdRkqt3'
def pyjwt(k, alg, tok):
    import jwt; jwt.decode(tok, k['pem'], algorithms=[alg], audience=AUD)
def jwcrypto_(k, alg, tok):
    from jwcrypto import jwk, jwt
    key = jwk.JWK.from_pem(k['pem']); jwt.JWT(jwt=tok, key=key, algs=[alg], expected_type='JWS')
def joserfc_(k, alg, tok):
    from joserfc import jwt, jwk
    key = jwk.import_key(k['pem']); jwt.decode(tok, key, algorithms=[alg])
def authlib_(k, alg, tok):
    from authlib.jose import JsonWebToken
    JsonWebToken([alg]).decode(tok, k['pem'])
def pyjose(k, alg, tok):
    from jose import jwt; jwt.decode(tok, k['pem'].decode(), algorithms=[alg], audience=AUD)
LIBS = [('PyJWT', 'PyJWT', pyjwt), ('jwcrypto', 'jwcrypto', jwcrypto_), ('joserfc', 'joserfc', joserfc_),
        ('Authlib', 'Authlib', authlib_), ('python-jose', 'python-jose', pyjose)]
rows = []
for name, dist, fn in LIBS:
    for alg, label, tok_of in [('ES256', 'ES256', lambda k: k['tok']), ('ML-DSA-65', 'ML-DSA-65', lambda k: k['tok']),
                               ('ML-DSA-65', 'ML-DSA-65 tampered', lambda k: tamper(k['tok']))]:
        k = K(alg)
        try: fn(k, alg, tok_of(k)); r = 'verified'
        except Exception as e: r = 'failed: ' + (type(e).__name__ + ': ' + str(e)).split('\n')[0][:110]
        rows.append([f'Python {platform.python_version()}', name, md.version(dist), label, r])
with open('out/python.csv', 'w', newline='') as f: csv.writer(f, quoting=csv.QUOTE_ALL).writerows(rows)
for r in rows: print(' | '.join(r))
print('cryptography', md.version('cryptography'))
