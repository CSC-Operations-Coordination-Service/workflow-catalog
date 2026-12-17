# Grafana plugin reusable workflow

[`grafana-plugin.yml`](../.github/workflows/grafana-plugin.yml) builds a Grafana
plugin, packages it as the zip Grafana installs, and delivers it as an nginx
image serving that zip. A Grafana on the swarm then installs the plugin from
inside the cluster, with no access to grafana.com:

```
GF_PLUGINS_PREINSTALL_SYNC=<plugin-id>@<version>@http://<service>:8080/<plugin-id>-<version>.zip
GF_PLUGINS_ALLOW_LOADING_UNSIGNED_PLUGINS=<plugin-id>     # unless signed
```

It replaces the three jobs each plugin repository used to write by hand
(`node-workflow.yml`, a `package` job, `docker-build.yml` with an nginx
Dockerfile of its own).

## Pipeline

| job | runs | does |
| --- | --- | --- |
| `checks` | `run-checks` (default on) | [`node-workflow.yml`](node-workflow.md): install, lint, build, test, optional SonarQube |
| `backend` | `go-version` set | Go backend in `golang:<go-version>`: `go-test-command`, `go-build-command` (Mage by default); modules through Nexus's `go-proxy`; the `gpx_*` binaries as an artifact |
| `package` | after the two above, when neither failed | install, version, build, backend binaries into `dist/`, optional signature, then the [`grafana-plugin-package`](../.github/actions/grafana-plugin-package/action.yml) action: `<plugin-id>-<version>.zip` and its `.sha256`, uploaded as the artifact `artifact-name` |
| `image` | `build-image` (default on), never on pull requests | [`docker-build.yml`](../.github/workflows/docker-build.yml): Nexus `docker-dev` on a branch build (tags `<branch>`, `sha-<short>`), `docker-prod` on a tag (`<x.y.z>`, `<x.y>`, `latest`) |

### Version

On a tag build (`version-from-tag`, default on) the version is the tag without
a leading `v` (`v1.2.3` or `1.2.3`, an optional `-pre` suffix), written to
`package.json` **before** the build, so the build puts it in `plugin.json`. On
any other build it is `package.json`'s. The package step refuses a zip whose
`plugin.json` says another version.

### The image

By default the workflow writes the image itself: `nginx-image`
(`nginxinc/nginx-unprivileged:1.27-alpine`), serving on 8080
`/<plugin-id>-<version>.zip`, its `.sha256`, `/<plugin-id>.zip` (whatever this
image carries) and `/health`. The Dockerfile travels in the artifact with the
zip, so the plugin repository needs none, and the image build only copies
files (the runners' BuildKit has no internet access).

To keep a repository's own Dockerfile, set `dockerfile` (and `docker-context`):
the artifact (the zip and its `.sha256`) is then extracted into `release-dir`
before the build.

### npm or yarn

`package-manager: yarn` (yarn 1) changes the default install and build
commands, and, before the install, points the `resolved` URLs of `yarn.lock`
that name the public registry at the Nexus registry `npm-context` set: yarn 1
fetches the URL written in the lockfile, and the runners do not reach the
public registry. It also writes the project's `.npmrc` with the registry, the
credentials as an unscoped `_auth` and `always-auth=true`: yarn 1 ignores the
scoped `//host/path/:_auth` line `npm-context` writes for npm, and fetched the
tarballs without credentials (Nexus answers 401). Both changes stay in the
job's workspace.

### Signing

Empty `sign-root-urls` (default): the zip is unsigned and Grafana must allow
it. Set it (comma-separated root URLs) and the repository secret
`GRAFANA_ACCESS_POLICY_TOKEN` to sign `dist/` with `@grafana/sign-plugin`
(through the Nexus npm registry) before packaging.

## Example

```yaml
name: CI/CD
on:
  push:
    branches: [main]
    tags: ['v[0-9]+.[0-9]+.[0-9]+']
  pull_request:
    branches: [main]

jobs:
  plugin:
    permissions:
      contents: read
      packages: write   # node-workflow.yml declares an optional image job with it
      id-token: write   # secrets-source: openbao
    uses: CSC-Operations-Coordination-Service/workflow-catalog/.github/workflows/grafana-plugin.yml@develop
    secrets: inherit
    with:
      runs-on: containerized
      secrets-source: openbao
      openbao-role: ci-my-plugin       # and ci-my-plugin-release, in OpenBao
      openbao-tools: nexus
      node-version: "22.23.3"
      image-name: my-plugin
      insecure-registry: true          # the Nexus Docker connector is plain HTTP
```

With a Go backend, add `go-version: "1.26.5"` (and `go-build-command` if it is
not `mage -v build:linux`).

## Inputs

The workflow file documents each input. The ones a caller usually sets:

| input | default | |
| --- | --- | --- |
| `image-name` | | required with `build-image` |
| `node-version` | `22` | a Debian image: the package step needs bash and python3 |
| `package-manager` | `npm` | `npm` or `yarn` |
| `working-directory` | `.` | the plugin's directory (monorepos) |
| `run-checks`, `run-lint`, `run-tests`, `lint-command`, `test-command`, `run-sonarqube` | on, on, on, `npm run lint`, `npm test`, off | passed to `node-workflow.yml` |
| `go-version`, `go-test-command`, `go-build-command` | none | the backend job |
| `package-exclude` | | globs left out of the zip (`*.map` always) |
| `sign-root-urls` | | signing |
| `dockerfile` | | the repository's own image instead of the default |
| `insecure-registry`, `scan-image`, `generate-sbom` | off | passed to `docker-build.yml` |
| `runs-on`, `secrets-source`, `openbao-role`, `openbao-tools` | | as every catalog workflow |

Outputs: `version`, `plugin-id`, `zip`.

## Tests

`bash tests/grafana_plugin_package_test.sh` checks the packaging script on fake
builds (layout, exclusions, execute bits, reproducible bytes, version and id
refusals). The workflow itself is only exercised by a caller's run.
