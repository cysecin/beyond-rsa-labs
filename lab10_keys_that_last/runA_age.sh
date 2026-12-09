#!/bin/bash
# Lab 10, Phase A1: age. Keys and files made with age v1.3.2 (classic X25519, post-quantum ML-KEM-768+X25519,
# passphrase) and v1.4.0 (its default, post-quantum); each file opened with age 1.1.1, 1.2.1, 1.3.1, 1.3.2, 1.4.0
# (static builds from the Go module proxy) and with the age each Ubuntu release ships. Exact messages kept.
# Runs inside l10-new with /lab = this folder. The lab passphrase lives only in this process's environment.
set -u
cd /lab
O=out/A/age; rm -rf "$O"; mkdir -p "$O"/keys "$O"/files "$O"/msgs
export LABPASS=$(head -c 18 /dev/urandom | base64)
B=bin
head -c 1048576 /dev/urandom > data/backup-1MiB.bin
# keys
$B/age-v1.3.2/age-keygen -o "$O"/keys/x25519.key 2>/dev/null
$B/age-v1.3.2/age-keygen -pq -o "$O"/keys/pq.key 2>/dev/null
$B/age-v1.4.0/age-keygen -o "$O"/keys/v14default.key 2>/dev/null
for k in x25519 pq v14default; do $B/age-v1.4.0/age-keygen -y "$O"/keys/$k.key > "$O"/keys/$k.pub; done
# sizes of keys
{ echo "key,recipient_chars,identity_chars"
  for k in x25519 pq v14default; do
    r=$(tr -d '\n' < "$O"/keys/$k.pub | wc -c); i=$(grep -v '^#' "$O"/keys/$k.key | tr -d '\n' | wc -c)
    echo "$k,$r,$i"; done; } > "$O"/key_sizes.csv
# files: classic and PQ with 1.3.2, 1.4.0 default key with 1.4.0, passphrase with 1.4.0 (typed on a terminal)
$B/age-v1.3.2/age -r "$(cat "$O"/keys/x25519.pub)" -o "$O"/files/x25519.age data/backup-1MiB.bin 2> "$O"/msgs/enc_x25519_v1.3.2.txt
$B/age-v1.4.0/age -r "$(cat "$O"/keys/x25519.pub)" -o "$O"/files/x25519_v14.age data/backup-1MiB.bin 2> "$O"/msgs/enc_x25519_v1.4.0.txt
$B/age-v1.3.2/age -r "$(cat "$O"/keys/pq.pub)" -o "$O"/files/pq.age data/backup-1MiB.bin 2> "$O"/msgs/enc_pq_v1.3.2.txt
$B/age-v1.4.0/age -r "$(cat "$O"/keys/v14default.pub)" -o "$O"/files/v14default.age data/backup-1MiB.bin 2> "$O"/msgs/enc_v14default_v1.4.0.txt
python3 tools/ttyrun.py LABPASS $B/age-v1.4.0/age -p -o "$O"/files/passphrase.age data/backup-1MiB.bin > "$O"/msgs/enc_passphrase_v1.4.0.txt 2>&1
# mixing classic and post-quantum recipients in one file
for v in v1.3.2 v1.4.0; do
  $B/age-$v/age -r "$(cat "$O"/keys/x25519.pub)" -r "$(cat "$O"/keys/pq.pub)" -o "$O"/files/mixed_$v.age data/backup-1MiB.bin > "$O"/msgs/enc_mixed_$v.txt 2>&1
  echo "exit=$?" >> "$O"/msgs/enc_mixed_$v.txt
done
# an older age asked to encrypt to a post-quantum recipient
for v in v1.1.1 v1.2.1; do
  $B/age-$v/age -r "$(cat "$O"/keys/pq.pub)" -o /dev/null data/backup-1MiB.bin > "$O"/msgs/enc_pq_$v.txt 2>&1; echo "exit=$?" >> "$O"/msgs/enc_pq_$v.txt
done
# header and file sizes
{ echo "file,file_bytes,overhead_bytes,header_bytes"
  for f in x25519 x25519_v14 pq v14default passphrase; do
    s=$(stat -c %s "$O"/files/$f.age); hb=$(python3 - "$O"/files/$f.age <<'PY'
import sys
d=open(sys.argv[1],'rb').read()
i=d.find(b'\n--- ')
print(d.find(b'\n',i+1)+1)
PY
); echo "$f,$s,$((s-1048576)),$hb"; done; } > "$O"/file_sizes.csv
$B/age-v1.4.0/age-inspect "$O"/files/pq.age > "$O"/msgs/inspect_pq.txt 2>&1
$B/age-v1.4.0/age-inspect "$O"/files/x25519.age > "$O"/msgs/inspect_x25519.txt 2>&1
# open every file with every version
echo "file,opened_with,result,message" > "$O"/matrix.csv
for f in x25519 pq v14default passphrase; do
  case $f in x25519) id="$O"/keys/x25519.key;; pq) id="$O"/keys/pq.key;; v14default) id="$O"/keys/v14default.key;; esac
  for v in v1.1.1 v1.2.1 v1.3.1 v1.3.2 v1.4.0; do
    if [ $f = passphrase ]; then
      out=$(python3 tools/ttyrun.py LABPASS $B/age-$v/age -d -o /tmp/o.bin "$O"/files/$f.age 2>&1); rc=$?
    else
      out=$($B/age-$v/age -d -i "$id" -o /tmp/o.bin "$O"/files/$f.age 2>&1); rc=$?
    fi
    if [ $rc = 0 ] && cmp -s /tmp/o.bin data/backup-1MiB.bin; then res=ok; else res=fail; fi
    msg=$(echo "$out" | tr '\r\n' '  ' | sed 's/"/""/g; s/  */ /g; s/^ //; s/ $//')
    echo "$f,age $v,$res,\"$msg\"" >> "$O"/matrix.csv; rm -f /tmp/o.bin
  done
done
echo done
