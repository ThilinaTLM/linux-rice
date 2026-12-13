---
name: aur-review
description: Use when the user asks whether AUR packages or a paru/yay upgrade list are safe to install, or wants PKGBUILDs reviewed for malicious or suspicious changes. Not for official repo (core/extra/multilib) packages beyond noting they are signed.
---

# AUR package security review

aur.archlinux.org blocks IPs that send bursts of requests (nginx 429, then TLS `unexpected eof`), which also breaks the user's own `paru`/`yay`. So fetch everything from the read-only GitHub mirror and send the AUR at most one batched RPC call.

## Fetching

- Run `python3 fetch.py --dir /tmp/aurcheck <pkg> ...` (path relative to this skill). It makes one RPC info call, clones each package base sequentially from `github.com/archlinux/aur` (branch = pkgbase; reruns pull instead), and prints AUR vs mirror versions plus maintainer, submitter and dates. Details land in `/tmp/aurcheck/report.json`.
- If the RPC call fails, do not retry it; rerun with `--no-rpc` if needed and tell the user the AUR may be blocking their IP (waiting usually clears it).
- A version mismatch means the mirror lags: say so for that package and review what the mirror has, or ask the user before touching aur.archlinux.org for it.
- Never use `web.fetch`, cgit URLs, `git clone https://aur.archlinux.org/...` or parallel requests against aur.archlinux.org.

## Review, per package

1. **Repo packages** (`core/`, `extra/`, `multilib/`, signed third-party repos): signed by the repo; list them as fine without review.
2. **History**: `git -C <dir> log --format='%h %ad %an <%ae> | %s' --date=short`. Flag a recent maintainer change, a new or orphan-adopted package, commits by someone other than the maintainer, or bot commits. For each, read the diff of the new maintainer's commits (`git log -p`), not just the latest.
3. **PKGBUILD and every file in the repo**:
   - `install=` scripts and anything in `prepare/build/package` beyond configure/make/install: network calls (`curl`, `wget`, `git` outside `source`), `base64`, `eval`, obfuscation, writes outside `$pkgdir`/`$srcdir`, `chmod`/`setcap` on odd paths, systemd units, cron, `/etc` edits.
   - Sources: upstream official domains, pinned versions or tags, real checksums (not `SKIP` except for `.sig`/git with signatures), `validpgpkeys` unchanged in diffs.
   - Patches and extra source files: see which files each touches (`grep '^+++ '`); build-file-only patches are routine, code patches need a look at where they come from (`From:`/`Subject:` headers, upstream commits). Compare extra files with Arch's official package on gitlab.archlinux.org when one exists.
   - A keyword hit is a lead, not a finding: check context (e.g. `curl` as a dependency).
4. **Prebuilt binaries (`-bin`, npm, etc.)**: download the upstream artifact with `curl` and hash it; compare with the PKGBUILD sums and upstream's published checksums or npm `dist.integrity`/provenance. Matching only proves it is the upstream release, so also note the upstream's trustworthiness.

Spread the work over sub-agents for long lists (one group of packages each, read-only `explore` profile), giving each the clone paths and this checklist.

## Report

Lead with the verdict. Then: repo packages (one line); binaries and how they were verified; source packages with anything that deserved a closer look and why it is fine or not; harmless packaging issues; what was not checked (e.g. source tarball hashes are left to makepkg). Mention the clone directory so the user can inspect it.
