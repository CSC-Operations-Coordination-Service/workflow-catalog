#!/usr/bin/env bash
# Behaviour of the ocs-layout "Build the secret mapping" step of
# .github/actions/openbao-secrets: its output, given to hashicorp/vault-action
# as `secrets`, must parse into one request per name. vault-action (v3.4.0,
# src/action.js parseSecretsInput) splits that input on ';' only, trims each
# entry, drops the empty ones, cuts the output name at the last '|', and wants
# exactly two words before it (path, key). The parser below follows it line by
# line. Run from anywhere: bash tests/openbao_secrets_map_test.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ACT="$ROOT/.github/actions/openbao-secrets/action.yml"
if ! python3 -c 'import yaml' 2>/dev/null; then
  echo "SKIP - python3 with PyYAML not found"; exit 0
fi
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   - $1"; else echo "FAIL - $1"; fail=1; fi; }

python3 - "$ACT" >"$tmp/map.sh" <<'PY'
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["runs"]["steps"]
print(next(s for s in steps if s.get("id") == "map")["run"])
PY

# map <SHARED> <REPO>: the requests vault-action would make, one per line,
# "path key name"; exit 1 with vault-action's own message when it would throw.
map() {
  : >"$tmp/out"
  SHARED="$1" REPO="$2" REPO_NAME=some-repo GITHUB_OUTPUT="$tmp/out" bash "$tmp/map.sh" || return 2
  parse "$tmp/out"
}
parse() {
  python3 - "$1" <<'PY'
import sys
text = open(sys.argv[1]).read()
value = text.split("secrets<<EOF_MAP\n", 1)[1].rsplit("EOF_MAP", 1)[0]
secrets = [k.strip() for k in value.split(";") if k and k.strip()]
for secret in secrets:
    path_spec, name = secret, None
    i = secret.rfind("|")
    if i > -1:
        path_spec, name = secret[:i].strip(), secret[i + 1:].strip()
        if not name:
            sys.exit('You must provide a value when mapping a secret to a name. Input: "%s"' % secret)
    parts = [p for p in path_spec.split() if p]
    if len(parts) != 2:
        sys.exit('You must provide a valid path and key. Input: "%s"' % secret)
    print(parts[0], parts[1], name)
PY
}

check "five repository names give five requests" \
  "[ \"\$(map '' 'NEXUS_HOST NEXUS_PORT NEXUS_USERNAME NEXUS_PASSWORD NEXUS_DOCKER_REGISTRY_DEV' | wc -l)\" = 5 ]"
check "each request reads ocs/data/ci/<repo>/<NAME>, key value, into NAME" \
  "map '' 'A B' | grep -qx 'ocs/data/ci/some-repo/A value A' && map '' 'A B' | grep -qx 'ocs/data/ci/some-repo/B value B'"
check "shared and repository names together give one request each" \
  "[ \"\$(map 'S1 S2' 'R1' | wc -l)\" = 3 ] && map 'S1 S2' 'R1' | grep -qx 'ocs/data/ci/shared/S2 value S2'"
check "one name still gives one request" "[ \"\$(map 'ONLY' '' | wc -l)\" = 1 ]"
check "names on several lines (a block scalar) give one request each" \
  "[ \"\$(map \$'X\nY\n' '' | wc -l)\" = 2 ]"
check "no name gives no request and no error" "[ -z \"\$(map '' '')\" ]"
# The output before the fix (one entry per line, no ';') must fail the way
# vault-action failed: this keeps the parser above honest.
printf 'secrets<<EOF_MAP\nocs/data/ci/r/A value | A\nocs/data/ci/r/B value | B\nEOF_MAP\n' >"$tmp/old"
check "the parser refuses the old, line-separated output" "! parse '$tmp/old' >/dev/null 2>&1"

[ "$fail" = 0 ] && echo "all checks passed" || { echo "some checks FAILED"; exit 1; }
