# Module 04: GitHub Actions CI/CD & Supply-Chain Security

Automates Bash linting, Python unit tests, Terraform validation, Trivy security scanning, and Docker image builds using GitHub Actions, publishing verified images to GitHub Container Registry (`ghcr.io`).

## Pipeline Overview ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml))
Triggered on every `push` and `pull_request` to `main`, with top-level `permissions: contents: read` and all third-party GitHub Actions pinned to full 40-character commit SHAs:

1. **`lint-and-test` job (`contents: read` only):**
   - Lints `module-01-linux-bash/host-guardian.sh` with `shellcheck -x`.
   - Sets up Python 3.13, installs pinned dependencies from `module-02-python-ops/requirements-dev.txt`, and runs `pytest -v module-02-python-ops/test_probe.py`.
   - Checks Terraform formatting (`terraform fmt -check -recursive`) and validates both `bootstrap` and `envs/dev` (`terraform init -backend=false && terraform validate`).
2. **`security-scan` job (`contents: read` only):**
   - Runs `aquasecurity/trivy-action` (`scan-type: fs`, `vuln,secret`) failing on fixable `CRITICAL` or `HIGH` findings.
3. **`build-and-push` job (`needs: [lint-and-test, security-scan]`, adds `packages: write`):**
   - Runs only after linting, tests, and filesystem scanning pass.
   - Builds `module-03-docker-compose/Dockerfile` with repo-root `context: .`, packaging the exact `module-02-python-ops/` code that was just tested.
   - Scans the built container image with `aquasecurity/trivy-action` (`scan-type: image`, failing on fixable `CRITICAL` or `HIGH` OS/Python vulnerabilities) on both PRs and `main` before pushing.
   - Uses `docker/metadata-action` to generate lowercase GHCR image names with short commit SHA and `latest` tags.
   - Authenticates with ephemeral `GITHUB_TOKEN` (no static registry credentials) and pushes to GHCR only on pushes to `main` after the image scan passes.

## Dependency Automation ([`.github/dependabot.yml`](../.github/dependabot.yml))
Weekly grouped Dependabot updates cover GitHub Actions, Docker (ignoring Python minor/major bumps so the Dockerfile stays aligned with Python 3.13 in CI), and Python `pip` dependencies across Modules 02 and 06.

## Fault Scenarios Tested
- **CLI 3-way merge conflict (local Git lab):** Created two diverging branches editing the same configuration line, merged both into `main`, and resolved the conflict markers manually from the terminal.
- **CI failure gate blocking Docker build:** An initial CI run failed in `lint-and-test` on `shellcheck` warnings (`SC1090` on dynamic `source` and `SC2012` on parsing `ls`), which properly blocked `build-and-push` via job dependencies. Fixed both with a `# shellcheck source=...` directive and `find -printf`.
