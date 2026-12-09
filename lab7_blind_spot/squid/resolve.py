#!/usr/bin/env python3
"""Resolve the .deb files a package needs on top of the ubuntu:26.04 image, from Ubuntu's signed indexes.

Usage: python3 -I resolve.py <idx dir> <base package list> <package>...   prints: name version filename sha256
Picks the highest version across resolute, resolute-updates and resolute-security; skips packages already in the base.
"""
import gzip, re, subprocess, sys
from functools import cmp_to_key
from pathlib import Path

idx, base_file, wanted = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
base = set(Path(base_file).read_text().split())


def vcmp(a, b):
    if a == b:
        return 0
    return -1 if subprocess.run(["dpkg", "--compare-versions", a, "lt", b]).returncode == 0 else 1


pkgs, provides = {}, {}
for f in sorted(idx.glob("resolute*_*.gz")):
    for stanza in gzip.decompress(f.read_bytes()).decode("utf-8", "replace").split("\n\n"):
        d = {}
        for line in stanza.splitlines():
            if line and not line[0].isspace() and ":" in line:
                k, v = line.split(":", 1)
                d[k] = v.strip()
        if "Package" not in d:
            continue
        cur = pkgs.get(d["Package"])
        if cur is None or vcmp(cur["Version"], d["Version"]) < 0:
            pkgs[d["Package"]] = d
        for p in filter(None, (x.strip().split(" ")[0] for x in d.get("Provides", "").split(","))):
            provides.setdefault(p, set()).add(d["Package"])

need, seen = [], set()


def dep_names(field):
    for group in filter(None, (g.strip() for g in field.split(","))):
        alts = [re.sub(r"[ (:].*", "", a.strip()) for a in group.split("|")]
        yield alts


def add(name):
    if name in seen or name in base:
        return
    seen.add(name)
    d = pkgs.get(name)
    if d is None:
        prov = sorted(provides.get(name, []))
        if not prov:
            print(f"# missing: {name}", file=sys.stderr)
            return
        if any(p in base or p in seen for p in prov):
            return
        return add(prov[0])
    need.append(d)
    for field in ("Pre-Depends", "Depends"):
        for alts in dep_names(d.get(field, "")):
            if any(a in base or a in seen for a in alts):
                continue
            pick = next((a for a in alts if a in pkgs or a in provides), None)
            if pick:
                add(pick)
            else:
                print(f"# unresolved: {alts} for {name}", file=sys.stderr)


for w in wanted:
    add(w)
for d in need:
    print(d["Package"], d["Version"], d["Filename"], d["SHA256"])
