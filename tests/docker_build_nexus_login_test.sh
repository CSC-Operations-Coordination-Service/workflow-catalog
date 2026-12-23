#!/usr/bin/env bash
# openbao-nexus-login of docker-build.yml: the input, the step that checks it,
# and the Nexus read that follows it.
# Run from anywhere: bash tests/docker_build_nexus_login_test.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DOCKER="$ROOT/.github/workflows/docker-build.yml"
fail=0
check() { if eval "$2"; then echo "ok   - $1"; else echo "FAIL - $1"; fail=1; fi; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

if ! python3 -c 'import yaml' 2>/dev/null; then
  echo "SKIP - python3 with PyYAML not found"; exit 0
fi

# The run: body of the check step, and the with: of the Nexus read, from the YAML.
python3 - "$DOCKER" "$tmp" <<'EOF'
import json, sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
steps = wf["jobs"]["docker"]["steps"]
names = [s.get("name") for s in steps]
check = steps[names.index("Check openbao-nexus-login")]
read = steps[names.index("Read secrets from OpenBao")]
open(sys.argv[2] + "/check.sh", "w").write(check["run"])
inp = wf.get("on", wf.get(True))["workflow_call"]["inputs"]["openbao-nexus-login"]
json.dump({"shell": check.get("shell"), "if": check.get("if"),
           "check_at": names.index("Check openbao-nexus-login"),
           "read_at": names.index("Read secrets from OpenBao"),
           "first_check_at": names.index("Check secrets-source and openbao-tools"),
           "build_at": min(i for i, s in enumerate(steps) if "docker/build-push-action" in s.get("uses", "")),
           "default": inp.get("default"), "type": inp.get("type"),
           "shared": read["with"].get("shared"), "repo": read["with"].get("repo")},
          open(sys.argv[2] + "/facts.json", "w"))
EOF
[ -s "$tmp/facts.json" ] || { echo "FAIL - the facts of docker-build.yml could not be read"; exit 1; }
fact() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$tmp/facts.json" "$1"; }

check "the input defaults to shared, a string" "[ \"\$(fact default)\" = shared ] && [ \"\$(fact type)\" = string ]"
check "the check step runs under sh, with no if:" "[ \"\$(fact shell)\" = sh ] && [ \"\$(fact if)\" = None ]"
check "it runs after the secrets-source check, before the Nexus read and the build" \
  "[ \$(fact first_check_at) -lt \$(fact check_at) ] && [ \$(fact check_at) -lt \$(fact read_at) ] && [ \$(fact read_at) -lt \$(fact build_at) ]"
check "with repo, the read's shared list is off" \
  "fact shared | grep -qF \"inputs.openbao-nexus-login != 'repo' &&\""
check "with repo, the read takes the five names from the repository, the dev registry only" \
  "[ \"\$(fact repo)\" = \"\\\${{ inputs.openbao-nexus-login == 'repo' && 'NEXUS_HOST NEXUS_PORT NEXUS_USERNAME NEXUS_PASSWORD NEXUS_DOCKER_REGISTRY_DEV' || '' }}\" ]"

# The step under every sh it can meet (GitHub runs `sh -e {0}`).
shells="bash"
command -v dash >/dev/null 2>&1 && shells="dash $shells" || echo "SKIP - dash not found"
for sh in $shells; do
  run() {  # run <login> <source> <tools> <environment> <ref_type>
    local s=(dash -e); [ "$sh" = bash ] && s=(bash --posix -e)
    env -i PATH="$PATH" NEXUS_LOGIN="$1" SECRETS_SOURCE="$2" OPENBAO_TOOLS="$3" ENVIRONMENT="$4" REF_TYPE="$5" \
      "${s[@]}" "$tmp/check.sh" 2>&1
  }
  ok()  { run "$@" >/dev/null; }
  err() { run "$@" || true; }
  check "[$sh] parses (-n)" "$sh -n '$tmp/check.sh'"
  check "[$sh] shared passes in every mode, whatever else is set" \
    "ok shared github '' dev branch && ok shared openbao nexus prod tag && ok shared openbao '' dev branch"
  check "[$sh] repo passes: openbao, no nexus tool, dev, a branch build" \
    "ok repo openbao '' dev branch && ok repo openbao 'sonarqube dependency-track' dev branch"
  check "[$sh] repo passes on a pull request build (ref_type empty)" "ok repo openbao '' dev ''"
  check "[$sh] repo passes on a tag build with environment dev" "ok repo openbao '' dev tag"
  check "[$sh] refuses another value, naming it" \
    "! ok Repo openbao '' dev branch && err Repo openbao '' dev branch | grep -qF \"must be 'shared' (the default) or 'repo', got 'Repo'\""
  check "[$sh] refuses an empty value and a newline in it" \
    "! ok '' openbao '' dev branch && ! ok \$'repo\\n' openbao '' dev branch"
  check "[$sh] refuses repo with secrets-source github" \
    "! ok repo github '' dev branch && err repo github '' dev branch | grep -q 'needs secrets-source: openbao'"
  check "[$sh] refuses repo with nexus in openbao-tools" \
    "! ok repo openbao nexus dev branch && ! ok repo openbao 'sonarqube nexus' dev branch && err repo openbao 'sonarqube nexus' dev branch | grep -q 'remove nexus from openbao-tools'"
  check "[$sh] refuses repo for prod, on a branch and on a tag build" \
    "! ok repo openbao '' prod branch && ! ok repo openbao '' prod tag && err repo openbao '' prod tag | grep -q 'environment: dev only'"
  check "[$sh] refuses repo with an empty environment" "! ok repo openbao '' '' tag"
done

# --- actionlint (pinned container)
if docker image inspect rhysd/actionlint:1.7.7 >/dev/null 2>&1 || docker pull -q rhysd/actionlint:1.7.7 >/dev/null 2>&1; then
  check "actionlint is clean on docker-build.yml" "docker run --rm -v '$ROOT:/r' -w /r rhysd/actionlint:1.7.7 -color=false .github/workflows/docker-build.yml >'$tmp/al' 2>&1 || (cat '$tmp/al'; false)"
else
  echo "SKIP - actionlint image unavailable"
fi
exit $fail
