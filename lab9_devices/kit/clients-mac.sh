#!/bin/bash
# CysecIn Lab 9: the Mac's own browsers and tools, one port each (see ports.csv). Each browser opens one tab that
# stops at a certificate warning: the listener has recorded the first message by then. Nothing is installed or changed.
cd "$(dirname "$0")" || exit 1
H=127.0.0.1; W=5
NODE=$(command -v node)
if [ -z "$NODE" ] && [ -s "$HOME/.nvm/nvm.sh" ]; then . "$HOME/.nvm/nvm.sh" >/dev/null 2>&1; NODE=$(command -v node); fi
OSSL=/opt/homebrew/bin/openssl; [ -x "$OSSL" ] || OSSL=$(command -v openssl)
CLT=no; xcode-select -p >/dev/null 2>&1 && CLT=yes
v() { printf '%-26s %s\n' "$1" "$2"; }
lim() { "$@" & local p=$!; ( sleep 20; kill "$p" 2>/dev/null ) & local w=$!; wait "$p" 2>/dev/null; kill "$w" 2>/dev/null; }
plist() { defaults read "$1/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "not installed"; }
PYGET='import ssl,sys,urllib.request as u
c=ssl._create_unverified_context()
try: print("python:", u.urlopen(sys.argv[1], context=c, timeout=10).status)
except Exception as e: print("python:", e)'

echo "== versions"
v "macOS" "$(sw_vers -productVersion) ($(sw_vers -buildVersion))"
v "Safari" "$(plist /Applications/Safari.app)"
v "Chrome" "$(plist '/Applications/Google Chrome.app')"
v "Firefox" "$(plist /Applications/Firefox.app)"
v "Brave" "$(plist '/Applications/Brave Browser.app')"
v "curl (macOS)" "$(/usr/bin/curl --version | head -1)"
v "python3" "$(command -v python3) $(python3 -c 'import ssl,sys;print(sys.version.split()[0], ssl.OPENSSL_VERSION)' 2>&1)"
[ "$CLT" = yes ] && v "python3 (macOS)" "$(/usr/bin/python3 -c 'import ssl,sys;print(sys.version.split()[0], ssl.OPENSSL_VERSION)' 2>&1)"
v "node" "$NODE $("$NODE" -p 'process.version+" OpenSSL "+process.versions.openssl' 2>&1)"
v "java" "$(java -version 2>&1 | head -1)"
v "openssl (Homebrew)" "$("$OSSL" version 2>&1)"
v "openssl (macOS)" "$(/usr/bin/openssl version 2>&1)"

echo "== browsers"
open -a Safari "https://$H:9441/"; sleep $W
open -a "Google Chrome" "https://$H:9442/"; sleep $W
open -a Firefox "https://$H:9443/"; sleep $W
open -a "Brave Browser" "https://$H:9444/"; sleep $W
open -a Safari "https://$H:9457/"; sleep $W

echo "== command-line tools"
lim /usr/bin/curl -sk -m 10 -o /dev/null -w 'curl: %{http_code} %{errormsg}\n' "https://$H:9445/"
lim /usr/bin/curl -sk -m 10 -o /dev/null -w 'curl (server needs PQ): %{http_code} %{errormsg}\n' "https://$H:9455/"
lim nscurl "https://$H:9446/" 2>&1 | tail -2
lim nscurl "https://$H:9458/" 2>&1 | tail -2
lim python3 -c "$PYGET" "https://$H:9447/"
[ "$CLT" = yes ] && lim /usr/bin/python3 -c "$PYGET" "https://$H:9452/"
lim "$NODE" -e "require('https').get(process.argv[1],{rejectUnauthorized:false},r=>{r.resume();console.log('node:',r.statusCode)}).on('error',e=>console.log('node:',e.code))" "https://$H:9448/"
lim java Get.java "https://$H:9449/"
lim java Get.java "https://$H:9456/"
echo | lim "$OSSL" s_client -connect "$H:9450" -brief 2>&1 | head -4
echo | lim /usr/bin/openssl s_client -connect "$H:9451" 2>&1 | grep -E 'Protocol|Cipher is|Server Temp Key' | head -3
sleep 3
echo "== recorded"; grep '^#' results/listener.log | tail -25
