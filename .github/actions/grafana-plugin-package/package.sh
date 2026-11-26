#!/usr/bin/env bash
# Packages a built Grafana plugin as Grafana installs it: <id>-<version>.zip
# holding one folder <id>/, plus <id>-<version>.zip.sha256.
#
#   package.sh <dist-dir> <version> <out-dir> [exclude-glob ...]
#
# - <dist-dir>: the build output (plugin.json at its top). Not changed, except
#   the execute bit set on backend binaries (gpx_*).
# - <version>: the version the zip must carry. plugin.json's info.version must
#   equal it (the build writes it from package.json): a mismatch stops here, so
#   a zip named 1.2.3 never holds a plugin that says 1.2.2.
# - exclude globs, matched against paths inside <id>/ (fnmatch, `*` crosses
#   `/`): source maps (*.map) are always left out.
#
# Prints the zip's name on the last line. Needs bash, python3 and sha256sum
# (Debian-based node and golang images have all three); no network.
set -euo pipefail

[ "$#" -ge 3 ] || { echo "usage: package.sh <dist-dir> <version> <out-dir> [exclude-glob ...]" >&2; exit 2; }
DIST="$1"; VERSION="$2"; OUT="$3"; shift 3

[ -f "$DIST/plugin.json" ] || { echo "::error::no plugin.json in $DIST: build the plugin first" >&2; exit 1; }
case "$VERSION" in
  '' | *[!0-9A-Za-z.+-]*) echo "::error::version '$VERSION' is not a plugin version (letters, digits, . + - only)" >&2; exit 1 ;;
esac
command -v python3 >/dev/null || { echo "::error::python3 is required (use a Debian-based image, not -alpine)" >&2; exit 1; }

# Backend binaries lose their execute bit in artifacts; Grafana cannot start them without it.
find "$DIST" -maxdepth 1 -type f -name 'gpx_*' -exec chmod +x {} +

mkdir -p "$OUT"
python3 - "$DIST" "$VERSION" "$OUT" "$@" <<'PY'
import fnmatch, json, os, stat, sys, zipfile

dist, version, out, *excludes = sys.argv[1:]
excludes = ["*.map"] + excludes
with open(os.path.join(dist, "plugin.json"), encoding="utf-8") as handle:
    plugin = json.load(handle)
plugin_id = plugin.get("id") or ""
built = (plugin.get("info") or {}).get("version")
if not plugin_id or "/" in plugin_id or plugin_id.startswith("."):
    sys.exit(f"::error::plugin.json has no usable id ({plugin_id!r})")
if built != version:
    sys.exit(f"::error::plugin.json says version {built!r}, the zip is for {version!r}: "
             "set the version before the build (package.json), not after")

name = f"{plugin_id}-{version}.zip"
path = os.path.join(out, name)
entries = []
for root, dirs, files in os.walk(dist):
    dirs.sort()
    for file in sorted(files):
        full = os.path.join(root, file)
        rel = os.path.relpath(full, dist).replace(os.sep, "/")
        if any(fnmatch.fnmatch(rel, pattern) for pattern in excludes):
            continue
        entries.append((full, rel))

with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
    for full, rel in entries:
        info = zipfile.ZipInfo(f"{plugin_id}/{rel}", date_time=(1980, 1, 1, 0, 0, 0))
        mode = 0o755 if os.stat(full).st_mode & stat.S_IXUSR else 0o644
        info.external_attr = (stat.S_IFREG | mode) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(full, "rb") as handle:
            archive.writestr(info, handle.read(), compresslevel=9)

# Read back what Grafana will read.
with zipfile.ZipFile(path) as archive:
    names = archive.namelist()
    zipped = json.loads(archive.read(f"{plugin_id}/plugin.json"))
    if (zipped.get("info") or {}).get("version") != version:
        sys.exit(f"::error::{name}: plugin.json inside the zip is not version {version}")
    for info in archive.infolist():
        base = info.filename.rsplit("/", 1)[-1]
        if base.startswith("gpx_") and not (info.external_attr >> 16) & stat.S_IXUSR:
            sys.exit(f"::error::{name}: {info.filename} is not executable")
print(f"{len(names)} files in {name}", file=sys.stderr)
print(name)
PY
