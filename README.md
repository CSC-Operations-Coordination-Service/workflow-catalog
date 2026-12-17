# workflow-catalog

A catalog of **composable GitHub Actions building blocks** — reusable workflows
and composite actions — shared across projects (Python, Node/React) and consumed
both in this repo and from other repositories.

## Start here

📖 **[docs/README.md](docs/README.md)** — the catalog overview: architecture, the
full building-block reference, composition styles, use cases, and conventions.

## Building blocks at a glance

| Component | Type | Purpose |
| --- | --- | --- |
| [`python-ci.yml`](.github/workflows/python-ci.yml) | reusable workflow | Python test → build → publish (Nexus) |
| [`sbom.yml`](.github/workflows/sbom.yml) | reusable workflow | Package CycloneDX SBOM → Dependency-Track |
| [`docker-build.yml`](.github/workflows/docker-build.yml) | reusable workflow | Image build + push (+ image SBOM, + optional Checkov/Grype/Dockle scans, + optional Cosign signing) |
| [`gitleaks.yml`](.github/workflows/gitleaks.yml) | reusable workflow | Secret scanning (Gitleaks) — reusable + self-triggering |
| [`node-workflow.yml`](.github/workflows/node-workflow.yml) | reusable workflow | Node/React CI (all-in-one, toggleable) |
| [`grafana-plugin.yml`](.github/workflows/grafana-plugin.yml) | reusable workflow | Grafana plugin: build → zip → nginx image serving it (optional Go backend, signing) |
| [`nexus-context`](.github/actions/nexus-context/action.yml) | composite action | pip/twine config for a Nexus dev/prod context |
| [`npm-context`](.github/actions/npm-context/action.yml) | composite action | npm config for a Nexus registry (the Node counterpart) |
| [`grafana-plugin-package`](.github/actions/grafana-plugin-package/action.yml) | composite action | Package a built Grafana plugin as the zip Grafana installs |
| [`dependency-track-upload`](.github/actions/dependency-track-upload/action.yml) | composite action | Upload a CycloneDX SBOM to Dependency-Track |
| [`gitleaks-scan`](.github/actions/gitleaks-scan/action.yml) | composite action | Gitleaks secret scan of the checked-out repo |
| [`checkov-scan`](.github/actions/checkov-scan/action.yml) | composite action | Checkov IaC misconfiguration lint (Dockerfile, K8s, Terraform, …) |
| [`syft-sbom`](.github/actions/syft-sbom/action.yml) | composite action | Syft CycloneDX SBOM of an image, directory or file |
| [`grype-scan`](.github/actions/grype-scan/action.yml) | composite action | Grype CVE gate on an image, directory or SBOM |
| [`cosign-sign`](.github/actions/cosign-sign/action.yml) | composite action | Cosign key-based image signing, by digest |
| [`python-demo.yml`](.github/workflows/python-demo.yml) | caller | Builds the in-repo `python-demo` example |

## Docs

- [CI/CD catalog overview](docs/README.md)
- [Required secrets](.github/SECRETS.md)
- [SBOM & Dependency-Track](docs/sbom-dependency-track.md)
- [Security scanning (Gitleaks & Grype)](docs/security-scanning.md)
- [Node/React reusable workflow](docs/node-workflow.md)
- [Grafana plugin reusable workflow](docs/grafana-plugin.md)
- [Manual develop image builds](docs/manual-docker-build-develop.md)
- [Releasing and pinning the catalog](docs/releasing.md)

## `python-demo`

The [`python-demo`](python-demo) package is a PyScaffold-generated example that
exercises the catalog end-to-end. See [PYTHON.md](PYTHON.md) for local setup.
