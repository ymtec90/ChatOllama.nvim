#!/usr/bin/env bash
set -euo pipefail

# 1. Fail if any Icon\r or .DS_Store is tracked or unignored in git status
python3 - <<'PY'
import os, subprocess, sys

forbidden = {"Icon", "Icon\r", ".DS_Store"}

tracked = subprocess.check_output(["git", "ls-files"], text=True).splitlines()
bad_tracked = [p for p in tracked if os.path.basename(p) in forbidden]
if bad_tracked:
    sys.stderr.write("ERROR: Tracked forbidden files in git index:\n  " + "\n  ".join(bad_tracked) + "\n")
    sys.exit(1)

status_lines = subprocess.check_output(["git", "status", "--porcelain"], text=True).splitlines()
bad_status = []
for line in status_lines:
    path = line[3:].strip().strip('"')
    if os.path.basename(path) in forbidden or path.endswith("Icon\\r"):
        bad_status.append(path)
if bad_status:
    sys.stderr.write("ERROR: Unignored forbidden files in git status:\n  " + "\n  ".join(bad_status) + "\n")
    sys.exit(1)
PY

# 2. Fail if any .lua, .md, .json, .yml, or .yaml file starts with a UTF-8 BOM
python3 - <<'PY'
import pathlib, sys

exts = {".lua", ".md", ".json", ".yml", ".yaml"}
bad = []
for p in sorted(pathlib.Path(".").rglob("*")):
    if p.is_file() and ".git" not in p.parts and ".tests" not in p.parts and p.suffix in exts:
        if p.read_bytes().startswith(b"\xef\xbb\xbf"):
            bad.append(str(p))

if bad:
    sys.stderr.write("ERROR: UTF-8 BOM detected in:\n  " + "\n  ".join(bad) + "\n")
    sys.exit(1)
PY

# 3. Fail if any non-comment line in lua/ contains an external HTTP/HTTPS URL
python3 - <<'PY'
import pathlib, re, sys

url_re = re.compile(r"https?://(?!(?:localhost|127\.0\.0\.1)\b)[a-zA-Z0-9._-]+", re.IGNORECASE)
violations = []

for p in sorted(pathlib.Path("lua").rglob("*.lua")):
    for lineno, line in enumerate(p.read_text(encoding="utf-8").splitlines(), start=1):
        stripped = line.lstrip()
        if stripped.startswith("--"):
            continue
        if url_re.search(line):
            violations.append(f"{p}:{lineno}: {line.strip()}")

if violations:
    sys.stderr.write("ERROR: External runtime URL(s) detected in lua/:\n  " + "\n  ".join(violations) + "\n")
    sys.exit(1)
PY

# 4. Fail if any lua/ or plugin/ file uses forbidden v1 dependencies or deprecated Neovim APIs
python3 - <<'PY'
import pathlib, re, sys

forbidden_re = re.compile(
    r"""(?:require\s*\(\s*["'](?:nui|plenary|telescope)\.|vim\.loop\b|nvim_buf_set_option\b|nvim_win_set_option\b)"""
)
violations = []

for root_dir in ("lua", "plugin"):
    for p in sorted(pathlib.Path(root_dir).rglob("*.lua")):
        for lineno, line in enumerate(p.read_text(encoding="utf-8").splitlines(), start=1):
            if line.lstrip().startswith("--"):
                continue
            if forbidden_re.search(line):
                violations.append(f"{p}:{lineno}: {line.strip()}")

if violations:
    sys.stderr.write("ERROR: Forbidden v1 dependency/API detected:\n  " + "\n  ".join(violations) + "\n")
    sys.exit(1)
PY

echo "Repo hygiene OK"
