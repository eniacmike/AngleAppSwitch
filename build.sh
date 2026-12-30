#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

VERSION="$(grep '^version=' module.prop | head -n 1 | cut -d'=' -f2- | tr -d '\r')"
mkdir -p dist
OUT_ZIP="$ROOT_DIR/dist/AngleAppSwitch-${VERSION}.zip"

echo "==> Checking shell script syntax..."
for f in customize.sh post-fs-data.sh service.sh boot-completed.sh uninstall.sh bin/angle_ctl.sh; do
  sh -n "$f"
done

echo "==> Checking for accidental CRLF line endings..."
if grep -rn $'\r' module.prop customize.sh post-fs-data.sh service.sh boot-completed.sh uninstall.sh bin/angle_ctl.sh webroot/index.html META-INF/; then
  echo "ERROR: CRLF detected in module files!" >&2
  exit 1
fi

echo "==> Validating WebUI handlers and packaging $OUT_ZIP..."
python3 - "$ROOT_DIR" "$OUT_ZIP" <<'PY'
import os, re, sys, zipfile

src_dir, out_zip = sys.argv[1], sys.argv[2]

with open(os.path.join(src_dir, "webroot/index.html"), encoding="utf-8") as f:
    html = f.read()
js = re.search(r"<script>(.*)</script>", html, re.S).group(1)
onclicks = set(re.findall(r'onclick="([A-Za-z0-9_]+)\(', html))
defs = set(re.findall(r'(?:async\s+)?function\s+([A-Za-z0-9_]+)\s*\(', js))
assert not (onclicks - defs), f"Missing WebUI handlers: {onclicks - defs}"
ids_used = set(re.findall(r"getElementById\('([^']+)'\)", js))
ids_html = set(re.findall(r'id="([^"]+)"', html))
assert not (ids_used - ids_html), f"Missing WebUI DOM IDs: {ids_used - ids_html}"

include_paths = [
    "META-INF/com/google/android/update-binary",
    "META-INF/com/google/android/updater-script",
    "module.prop",
    "customize.sh",
    "post-fs-data.sh",
    "service.sh",
    "boot-completed.sh",
    "uninstall.sh",
    "bin/angle_ctl.sh",
    "webroot/index.html",
]
exec_files = {
    "META-INF/com/google/android/update-binary",
    "customize.sh",
    "post-fs-data.sh",
    "service.sh",
    "boot-completed.sh",
    "uninstall.sh",
    "bin/angle_ctl.sh",
}

with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for rel in include_paths:
        full = os.path.join(src_dir, rel)
        zi = zipfile.ZipInfo(rel)
        zi.compress_type = zipfile.ZIP_DEFLATED
        mode = 0o755 if rel in exec_files else 0o644
        zi.external_attr = (0o100000 | mode) << 16
        with open(full, "rb") as fp:
            zf.writestr(zi, fp.read())

print(f"Successfully built {out_zip} ({os.path.getsize(out_zip)} bytes)")
PY
