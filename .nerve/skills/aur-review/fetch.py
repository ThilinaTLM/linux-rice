#!/usr/bin/env python3
"""Fetch AUR package repos for review without hammering aur.archlinux.org.

- One batched RPC info call to aur.archlinux.org (metadata only; skipped with --no-rpc).
- Git repos come from the read-only GitHub mirror (github.com/archlinux/aur, one branch per pkgbase).
- Compares the mirror's .SRCINFO version with the AUR's version.

Usage: fetch.py [--dir DIR] [--no-rpc] pkg [pkg ...]
Writes DIR/<pkgbase>/ clones and DIR/report.json; prints a table.
"""
import argparse, json, os, subprocess, sys, urllib.parse, urllib.request
from datetime import datetime, timezone

MIRROR = "https://github.com/archlinux/aur.git"
RPC = "https://aur.archlinux.org/rpc/v5/info?"


def rpc_info(names):
    out = {}
    for i in range(0, len(names), 150):  # URI length limit ~200 pkgs
        q = "&".join("arg[]=" + urllib.parse.quote(n) for n in names[i:i + 150])
        with urllib.request.urlopen(RPC + q, timeout=30) as r:
            for x in json.load(r)["results"]:
                out[x["Name"]] = x
    return out


def srcinfo_version(path):
    v = r = e = ""
    try:
        for line in open(os.path.join(path, ".SRCINFO")):
            k, _, val = line.strip().partition(" = ")
            if k == "pkgver" and not v: v = val
            elif k == "pkgrel" and not r: r = val
            elif k == "epoch" and not e: e = val + ":"
    except FileNotFoundError:
        return None
    return f"{e}{v}-{r}"


def fetch(base, d):
    path = os.path.join(d, base)
    if os.path.isdir(os.path.join(path, ".git")):
        cmd = ["git", "-C", path, "pull", "-q", "--ff-only"]
    else:
        cmd = ["git", "clone", "-q", "--branch", base, "--single-branch", MIRROR, path]
    p = subprocess.run(cmd, capture_output=True, text=True)
    return path, (p.stderr.strip().splitlines() or [""])[-1] if p.returncode else ""


def day(ts):
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y-%m-%d") if ts else ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="/tmp/aurcheck")
    ap.add_argument("--no-rpc", action="store_true")
    ap.add_argument("pkgs", nargs="+")
    a = ap.parse_args()
    names = [p.removeprefix("aur/") for p in a.pkgs]
    os.makedirs(a.dir, exist_ok=True)

    info, rpc_error = {}, None
    if not a.no_rpc:
        try:
            info = rpc_info(names)
        except Exception as e:  # blocked/throttled: do not retry
            rpc_error = str(e)
            print(f"RPC failed ({e}); continuing without AUR metadata. Do not retry.", file=sys.stderr)

    rows = []
    for n in names:
        x = info.get(n, {})
        base = x.get("PackageBase", n)
        path, err = fetch(base, a.dir)
        mv = srcinfo_version(path)
        av = x.get("Version")
        rows.append({
            "name": n, "base": base, "path": path, "aur_version": av, "mirror_version": mv,
            "match": (av == mv) if av and mv else None, "fetch_error": err or None,
            "maintainer": x.get("Maintainer"), "submitter": x.get("Submitter"),
            "first_submitted": day(x.get("FirstSubmitted")), "last_modified": day(x.get("LastModified")),
            "votes": x.get("NumVotes"), "out_of_date": bool(x.get("OutOfDate")),
            "orphan": bool(x) and not x.get("Maintainer"), "not_in_aur": bool(info) and not x,
        })

    json.dump({"rpc_error": rpc_error, "packages": rows}, open(os.path.join(a.dir, "report.json"), "w"), indent=1)
    print(f"{'package':28} {'aur':22} {'mirror':22} {'ok':4} maintainer / submitter / first / modified")
    for r in rows:
        ok = {True: "yes", False: "NO", None: "?"}[r["match"]]
        extra = f"FETCH FAILED: {r['fetch_error']}" if r["fetch_error"] else \
            f"{r['maintainer']} / {r['submitter']} / {r['first_submitted']} / {r['last_modified']}"
        print(f"{r['name']:28} {str(r['aur_version']):22} {str(r['mirror_version']):22} {ok:4} {extra}")
    print(f"\nreport: {os.path.join(a.dir, 'report.json')}")


if __name__ == "__main__":
    main()
