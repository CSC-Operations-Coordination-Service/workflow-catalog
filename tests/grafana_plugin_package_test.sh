#!/usr/bin/env bash
# Behaviour of .github/actions/grafana-plugin-package/package.sh on fake build
# outputs in a temporary directory. Needs bash, python3; no network.
# Run from anywhere: bash tests/grafana_plugin_package_test.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/.github/actions/grafana-plugin-package/package.sh"
fail=0
check() { if eval "$2"; then echo "ok   - $1"; else echo "FAIL - $1"; fail=1; fi; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
zipnames() { python3 -c 'import sys,zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$1"; }
zipmode() { python3 -c 'import sys,zipfile; print(oct(zipfile.ZipFile(sys.argv[1]).getinfo(sys.argv[2]).external_attr >> 16 & 0o777))' "$1" "$2"; }

dist="$tmp/dist"; mkdir -p "$dist/img"
printf '{"id":"acme-demo-panel","type":"panel","info":{"version":"1.2.3"}}' > "$dist/plugin.json"
echo 'console.log(1)' > "$dist/module.js"; echo '{}' > "$dist/module.js.map"
echo svg > "$dist/img/logo.svg"; echo png > "$dist/img/dark.png"
echo bin > "$dist/gpx_demo_linux_amd64"; chmod 644 "$dist/gpx_demo_linux_amd64"

out="$(bash "$PKG" "$dist" 1.2.3 "$tmp/out" 2>/dev/null)"; rc=$?
check "packages a matching build (exit 0)" "[ $rc -eq 0 ]"
check "prints the zip name last" "[ \"\$(printf '%s\n' \"\$out\" | tail -n1)\" = acme-demo-panel-1.2.3.zip ]"
Z="$tmp/out/acme-demo-panel-1.2.3.zip"
check "the zip holds one folder named after the plugin id" "[ -z \"\$(zipnames $Z | grep -v '^acme-demo-panel/')\" ]"
check "plugin.json and module.js are inside" "zipnames $Z | grep -qx acme-demo-panel/plugin.json && zipnames $Z | grep -qx acme-demo-panel/module.js"
check "source maps are left out" "! zipnames $Z | grep -q '\.map$'"
check "a backend binary gets its execute bit, in the zip too" "[ \"\$(zipmode $Z acme-demo-panel/gpx_demo_linux_amd64)\" = 0o755 ]"
check "other files are 0644" "[ \"\$(zipmode $Z acme-demo-panel/module.js)\" = 0o644 ]"

bash "$PKG" "$dist" 1.2.3 "$tmp/out2" 'img/dark.png' >/dev/null 2>&1
check "an exclude glob leaves that file out" "! zipnames $tmp/out2/acme-demo-panel-1.2.3.zip | grep -q dark.png && zipnames $tmp/out2/acme-demo-panel-1.2.3.zip | grep -q logo.svg"

cp "$Z" "$tmp/first.zip"; touch "$dist/module.js"; bash "$PKG" "$dist" 1.2.3 "$tmp/out" >/dev/null 2>&1
check "the same build gives the same bytes (fixed dates, sorted)" "cmp -s $Z $tmp/first.zip"

msg="$(bash "$PKG" "$dist" 1.2.4 "$tmp/out3" 2>&1)"; rc=$?
check "a version plugin.json does not carry stops the step" "[ $rc -ne 0 ] && printf '%s' \"\$msg\" | grep -q \"says version '1.2.3'\" && [ ! -e $tmp/out3/acme-demo-panel-1.2.4.zip ]"
msg="$(bash "$PKG" "$tmp/nowhere" 1.2.3 "$tmp/out4" 2>&1)"; rc=$?
check "no plugin.json stops the step" "[ $rc -ne 0 ] && printf '%s' \"\$msg\" | grep -q 'no plugin.json'"
msg="$(bash "$PKG" "$dist" '1.2.3;rm' "$tmp/out5" 2>&1)"; rc=$?
check "a version with shell characters is refused" "[ $rc -ne 0 ] && printf '%s' \"\$msg\" | grep -q 'not a plugin version'"
printf '{"id":"../evil","info":{"version":"1.0.0"}}' > "$tmp/bad.json"; mkdir -p "$tmp/bad"; mv "$tmp/bad.json" "$tmp/bad/plugin.json"
msg="$(bash "$PKG" "$tmp/bad" 1.0.0 "$tmp/out6" 2>&1)"; rc=$?
check "a plugin id with a path in it is refused" "[ $rc -ne 0 ] && printf '%s' \"\$msg\" | grep -q 'no usable id'"

exit $fail
