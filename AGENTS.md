# AGENTS.md

Instructions for AI coding agents (and humans in a hurry) working in this
repository. Read this file before changing anything. For depth, follow the
links; this file says what is true and what must not be broken.

## What this repository is

Helm charts for [m8flow](https://github.com/AOT-Technologies/m8flow), published
as signed OCI artifacts to `oci://ghcr.io/aot-technologies/m8flow-charts`. The
repository is public: anything committed here is world-readable forever.

It is **not**:

- the application source (that is `AOT-Technologies/m8flow`; never change
  application behaviour from here);
- the place for any environment's values or secrets (AOT keeps those in a
  separate, private deployment repository).

## Layout

| Path | What it is |
|------|------------|
| `charts/<chart>/` | One chart: `Chart.yaml`, `values.yaml`, `templates/`, `ci/default-values.yaml`, `README.md.gotmpl`, generated `README.md` |
| `charts/common/` | Library chart derived from Bitnami common 2.31.3 (Apache-2.0). Bundled into every chart via `file://../common` |
| `charts/README.md` | The deployment guide: order, Secrets, commands. Its version block is generated |
| `_templates.gotmpl` | helm-docs templates shared by every chart README (install, verify, license) |
| `.github/workflows/lint-test.yaml` | PR and `develop` checks. Never publishes |
| `.github/workflows/release.yaml` | Publishes from `main` only, via `scripts/release.sh` |
| `scripts/` | `validate-templates.sh` (render + kubeconform), `release.sh`, `readme-skeleton.py`, `update-deploy-guide.py` |
| `ct.yaml`, `lintconf.yaml` | chart-testing and yamllint configuration |
| `Makefile` | `make check` = what CI runs |

## Rules you must not break

1. **Bump `version` in `Chart.yaml` for any change inside a chart directory**,
   README included. Follow SemVer as defined in
   [CONTRIBUTING.md](CONTRIBUTING.md#versioning): breaking for users → major;
   new optional capability → minor; fix or docs → patch. CI rejects a changed
   chart without a bump, and a published version is never rebuilt.
2. **Record the change in `artifacthub.io/changes`** (`kind`: added, changed,
   deprecated, removed, fixed, security). If the previous version was
   published (check: `helm show chart oci://ghcr.io/aot-technologies/m8flow-charts/<chart> --version <v>`
   succeeds), replace the list. If it was never published, append to it, so
   the first published version's notes cover everything.
3. **Document every value** in `values.yaml` with a helm-docs comment naming
   its full path, followed by a blank line:

   ```yaml
   # image.tag -- Image tag. Pin a released version; never `latest`.

   tag: ""
   ```

   Then run `make docs`. **Never edit a chart's `README.md` by hand**; edit
   `README.md.gotmpl` or `_templates.gotmpl`. CI fails on README drift.
4. **No secrets, no environment specifics.** No passwords, tokens, keys,
   AWS account IDs, ARNs, internal hostnames, database endpoints or
   file-system IDs in values, examples, docs, tests or commit messages.
   Credentials reach pods only through existing Kubernetes Secrets
   (`existingSecret` and similar). Examples use `example.com` and
   `<placeholders>`.
5. **No `latest` image tags.** First-party charts have no default `image.tag`
   and fail with `required` when it is missing. Keep it that way.
6. **Every `required` value has a placeholder in `ci/default-values.yaml`**
   (obviously fake: `ci-...`, `0.0.0-ci`), or CI cannot render the chart.
7. **Release names equal chart names** (`m8flow-backend`, not `backend`).
   Charts reach each other by those names (`http://m8flow-nats:4222`, the
   `m8flow-backend` ConfigMap, `m8flow-redis`), so do not hard-code anything
   that breaks this, and do not rename Services or ConfigMaps.
8. **The backend family shares one image tag.** `m8flow-backend`,
   `m8flow-celery-worker`, `m8flow-celery-beat`, `m8flow-nats-consumer`,
   `m8flow-notification-worker` and `m8flow-vault-provisioner` run the same
   image and database migration chain.
9. **`m8flow-celery-beat` runs exactly one replica** with `Recreate`; the
   template enforces it. Never add an HPA to it.
10. **Do not change selectors or StatefulSet `volumeClaimTemplates`** without
    a major version bump and upgrade notes: Kubernetes rejects those changes
    on upgrade.
11. **`charts/common` is Bitnami-derived.** Keep each file's upstream header,
    keep `NOTICE` accurate, and prefer adding helpers in the consuming chart.
12. **Branches:** work on a branch from `develop` and open the PR to
    `develop`. Never push to `main` or `develop` directly. Releasing is a
    PR from `develop` to `main` (merge commit). Hotfixes branch from `main`
    and are merged back to `develop`.
13. **Do not edit `release.yaml`'s file name or move publishing to another
    branch** without updating the cosign identity in `_templates.gotmpl`,
    `README.md` and `SECURITY.md`: signatures are verified against
    `.github/workflows/release.yaml@refs/heads/main`.
14. **Pin GitHub Actions to commit SHAs** with the version in a comment, and
    keep workflow `permissions` minimal.

## Commands

The Makefile targets are bash; on Windows use WSL or Git Bash. Tools and
versions are listed in [CONTRIBUTING.md](CONTRIBUTING.md#running-the-checks-locally).

```bash
make docs                       # after any values.yaml, README.md.gotmpl or Chart.yaml change
make lint                       # ct lint vs develop: schema, yamllint, version bump
make template                   # helm template | kubeconform (Kubernetes 1.36) for every chart
make check                      # all of the above; run before opening a PR

# One chart, quickly:
helm dependency build charts/<chart>
helm lint --strict charts/<chart> -f charts/<chart>/ci/default-values.yaml
helm template t charts/<chart> -f charts/<chart>/ci/default-values.yaml | kubeconform -strict -summary
```

Before claiming a template change is safe, render the chart before and after
with the same values and diff the output. State every difference.

## Making common changes

**Change a value or template**

1. Edit `values.yaml` / `templates/`; document new values (rule 3).
2. If the value must be set, add a `required` guard with a message that says
   what to set, and a placeholder in `ci/default-values.yaml`.
3. Bump the version, update `artifacthub.io/changes`.
4. `make docs && make check`.

**Add a chart**

1. Copy the closest existing chart's structure; depend on `common` with
   `repository: file://../common`, then `helm dependency update charts/<chart>`
   and commit `Chart.lock`.
2. Complete `Chart.yaml` like the others (description, `kubeVersion`, `home`,
   `sources`, `maintainers`, `icon`, OCI and Artifact Hub annotations).
3. Add `.helmignore` (copy one), `ci/default-values.yaml`, and
   `python3 scripts/readme-skeleton.py charts/<chart>`; fill in the README
   template.
4. Add the chart to the table in `README.md` and, if it is part of a normal
   install, to `charts/README.md`.

**Deprecate a chart**: set `deprecated: true` in `Chart.yaml`, bump the minor
version, and say what replaces it. The README shows a banner automatically.

## Deploying m8flow

[charts/README.md](charts/README.md) is the procedure. Summary of the order:
Redis and NATS → Secrets → `m8flow-iam` (wait for `Realm configuration
complete`) → `m8flow-backend` (wait for its migrations) → workers →
`m8flow-node-wire-proxy` and `m8flow-mcp-server-service` → `m8flow-designer`
last.

When an agent operates a real cluster:

- **Ask a human before any change to a running environment.** Show the plan
  first: `helm upgrade ... --dry-run=server`, or `helm template` of old and
  new versions and the diff.
- Never print, log or commit Secret contents. Refer to keys by name.
- Never `helm uninstall`, delete PVCs or Secrets, or drop databases without
  explicit approval for that exact action.
- After a CD pipeline has patched images, `helm upgrade` needs `image.tag`
  set to the running tag and `--force-conflicts`.

## Releasing

Automatic: merging to `main` runs `release.yaml`, which publishes every chart
whose version is not yet in GHCR (package → push → cosign sign → GitHub
Release). It never overwrites a version. To preview, run the workflow from
`main` with `dry_run` checked. Agents must not trigger a real release or
change package visibility; those are maintainer actions.

## Known traps

- **Generated passwords.** `m8flow-iam` and `m8flow-nats` generate passwords
  with Helm `lookup` when none are given. Under `helm template`, `--dry-run`
  or Argo CD, `lookup` is empty, so they regenerate on every render. Real
  installs use existing Secrets.
- **`m8flow-iam` with `auth.existingSecret`** does not need the
  `externalDatabase.*` values; the Secret supplies the connection.
- **`m8flow-minio`** reads credentials from a Secret named after the release
  (`m8flow-minio`). `existingSecret` only stops the chart creating it.
- **Executable bit.** Scripts must be committed executable. Commits from
  Windows drop the bit: `git update-index --chmod=+x scripts/<file>`.
- **Line endings.** `.gitattributes` forces LF; do not commit CRLF.
- **helm-docs on Windows** needs an absolute path for `_templates.gotmpl`
  (`--template-files=$(pwd)/_templates.gotmpl`).
- **Bitnami comments.** Many values still carry `##` explanation lines from
  Bitnami. They are fine; only `# key -- ...` lines become documentation.

## Where the truth is

| Question | Source |
|----------|--------|
| What a chart renders | its `templates/`, rendered with `helm template`, not its README |
| Default values | `values.yaml` |
| Published versions | `helm show chart oci://ghcr.io/aot-technologies/m8flow-charts/<chart> --version <v>`, or the GitHub Releases page |
| Branch, version and release policy | [CONTRIBUTING.md](CONTRIBUTING.md) |
| Install procedure | [charts/README.md](charts/README.md) |
| Security reporting | [SECURITY.md](SECURITY.md) |
