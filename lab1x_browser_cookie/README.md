# Lab 1x: a login token in a browser cookie

A small local server sets one signed token as an `HttpOnly` cookie, the way a login callback does, and Chromium
loads the next page. The script records the cookie's size, whether the browser stored it, and what it sent back.
Five token sizes: ES256, ML-DSA-44, ML-DSA-65, ML-DSA-87 and SLH-DSA-SHA2-128s.

## Run it

Needs Node.js and Playwright with Chromium, plus Docker for the tokens.

1. Make the tokens with Lab 1x's generator, then copy them here:

       (cd ../lab1x_seven_servers && mkdir -p out work && docker run --rm -v "$PWD":/lab nginx:1.29 sh /lab/gen.sh)
       cp ../lab1x_seven_servers/work/jwt_*.txt .

2. `npm install playwright && npx playwright install chromium`, then `node cookie_test.js`.

The server listens on 127.0.0.1:8099 only. The 6 December re-run (`../rerun-2026-12-06/cookie/`) repeats this
over HTTPS with a `Secure` cookie, in Chromium, Firefox and WebKit.
