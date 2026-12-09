python3 /w/grab.py 18443 /w/ff.json 1 & python3 /w/grab.py 18444 /w/cr.json 1 & python3 /w/grab.py 18445 /w/wk.json 1 &
sleep 1; cd /w && timeout 100 node visit.js; sleep 1; kill %1 %2 %3 2>/dev/null; true
