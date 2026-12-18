# m8flow Helm charts

[![Lint and test charts](https://github.com/AOT-Technologies/m8flow-charts/actions/workflows/lint-test.yaml/badge.svg?branch=develop)](https://github.com/AOT-Technologies/m8flow-charts/actions/workflows/lint-test.yaml)
[![Release charts](https://github.com/AOT-Technologies/m8flow-charts/actions/workflows/release.yaml/badge.svg)](https://github.com/AOT-Technologies/m8flow-charts/actions/workflows/release.yaml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

Helm charts for running [m8flow](https://github.com/AOT-Technologies/m8flow),
a multi-tenant platform for designing, automating and managing BPMN-based
business processes, on Kubernetes.

The charts are published as signed OCI artifacts to GitHub Container Registry:

```text
oci://ghcr.io/aot-technologies/charts/<chart>
```

## Quick start

Helm 3.8+ (Helm 4 recommended) installs charts straight from the registry; no
`helm repo add` is needed.

```console
helm show values oci://ghcr.io/aot-technologies/charts/m8flow-backend --version 2.0.3 > values.yaml
# edit values.yaml: every chart README lists the values you must set
helm install m8flow-backend oci://ghcr.io/aot-technologies/charts/m8flow-backend \
  --version 2.0.3 --namespace m8flow --create-namespace -f values.yaml
```

Always pin `--version`. Each chart README (linked below) lists its required
values, prerequisites and every parameter.

## Charts

| Chart | What it runs |
|-------|--------------|
| [m8flow-iam](charts/m8flow-iam) | Keycloak with m8flow's realm, theme and extensions |
| [m8flow-backend](charts/m8flow-backend) | The API, with an nginx sidecar; runs the database migrations |
| [m8flow-celery-worker](charts/m8flow-celery-worker) | Background tasks (backend image) |
| [m8flow-celery-beat](charts/m8flow-celery-beat) | Publishes the timer poll so BPMN timers fire. Exactly one instance |
| [m8flow-nats-consumer](charts/m8flow-nats-consumer) | Starts process instances from NATS events (backend image) |
| [m8flow-notification-worker](charts/m8flow-notification-worker) | Sends notifications published on NATS (backend image) |
| [m8flow-vault-provisioner](charts/m8flow-vault-provisioner) | Holds the only Vault credential that can create tenant roles; required when Vault is enabled |
| [m8flow-designer](charts/m8flow-designer) | The user interface |
| [m8flow-node-wire-proxy](charts/m8flow-node-wire-proxy) | Connector proxy for Service Tasks |
| [m8flow-mcp-server-service](charts/m8flow-mcp-server-service) | Model Context Protocol server for AI agents |
| [m8flow-redis](charts/m8flow-redis) | Redis: Celery broker and cache |
| [m8flow-nats](charts/m8flow-nats) | NATS JetStream: event and notification bus |
| [m8flow-minio](charts/m8flow-minio) | MinIO object storage |
| [m8flow-n8n](charts/m8flow-n8n) | n8n workflow automation, optional |
| [m8flow-postgresql](charts/m8flow-postgresql) | In-cluster PostgreSQL for development and tests only |
| [m8flow-connector-proxy](charts/m8flow-connector-proxy) | Connector proxy of m8flow 1.x; replaced by node-wire-proxy |
| [m8flow-frontend](charts/m8flow-frontend) | UI of m8flow 1.x; replaced by designer |
| [common](charts/common) | Library chart with shared helpers, bundled into every chart |

## Installing m8flow

m8flow is several charts installed into one namespace. In order:

1. **Shared services**, unless the namespace already has them:
   `m8flow-redis`, `m8flow-minio`, `m8flow-nats`. PostgreSQL is expected to be
   a managed database; `m8flow-postgresql` is for development only.
2. **Secrets.** The application charts read credentials from existing
   Kubernetes Secrets (`existingSecret` and similar), never from values.
   Create them first, from your secret manager.
3. **`m8flow-iam`.** Wait until its log says the realm configuration is
   complete, not just until the pod is running: the realm setup takes several
   minutes.
4. **`m8flow-backend`.**
5. **The workers:** `m8flow-celery-worker`, `m8flow-celery-beat`,
   `m8flow-nats-consumer`, `m8flow-notification-worker`, and
   `m8flow-vault-provisioner` if Vault is enabled.
6. **`m8flow-node-wire-proxy`.**
7. **`m8flow-designer`**, last, so its catch-all `/` route is evaluated after
   the backend's and Keycloak's.

### One image tag for the backend family

`m8flow-backend`, `m8flow-celery-worker`, `m8flow-celery-beat`,
`m8flow-nats-consumer`, `m8flow-notification-worker` and
`m8flow-vault-provisioner` run the same `m8flow-backend` image and must all
use the **same** `image.tag`. They share one database and migration chain: an
older image crash-loops once a newer one has migrated the database. The vault
provisioner also speaks a private HTTP contract with the backend that ships
inside the image.

These charts have no default `image.tag` and refuse to render without one, so
an install never silently runs an old image. Images are published to Docker
Hub under [`m8flow`](https://hub.docker.com/u/m8flow); release tags are never
reused, so the charts use `pullPolicy: IfNotPresent`.

### Two lines of the application

| Line | m8flow branch | Charts |
|------|---------------|--------|
| next-gen (2.x) | `main` | the current charts in this repository |
| 1.0.x (legacy) | `main-v1` | the `*-1.0.0` chart releases on the [Releases page](https://github.com/AOT-Technologies/m8flow-charts/releases) |

The next-gen charts do not fit the 1.0.x application: they expect
`existingSecret` and the next-gen configuration.

## Upgrading

```console
helm upgrade <release> oci://ghcr.io/aot-technologies/charts/<chart> --version <new> -n <namespace> -f values.yaml
```

- Read the chart's `artifacthub.io/changes` (in `helm show chart`) or its
  GitHub Release first. A major version means the upgrade needs action.
- If something other than Helm patches the image (a CD pipeline, for
  example), set `image.tag` in your values to the running tag first, or the
  upgrade rolls the image back. Helm 4 applies changes server-side; add
  `--force-conflicts` when another field manager owns a field.

## Using the charts with Argo CD

Register the registry once as an OCI Helm repository (no credentials are
needed; the packages are public):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: m8flow-charts
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository
stringData:
  type: helm
  name: m8flow-charts
  url: ghcr.io/aot-technologies/charts
  enableOCI: "true"
```

Then point an `Application` at a chart and version:

```yaml
spec:
  source:
    repoURL: ghcr.io/aot-technologies/charts
    chart: m8flow-backend
    targetRevision: 2.0.3
    helm:
      valueFiles: [...]
```

Charts that generate passwords when none are given (`m8flow-iam`,
`m8flow-nats`) generate new ones on every Argo CD render, because Argo CD
renders without cluster access. Give them explicit credentials or an existing
Secret.

## Verifying a chart

Every published chart is signed by this repository's release workflow with
[cosign](https://docs.sigstore.dev/) keyless signing:

```console
cosign verify ghcr.io/aot-technologies/charts/m8flow-backend:2.0.3 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch model, versioning rules,
local checks and the release process. Report security problems privately as
described in [SECURITY.md](SECURITY.md).

## License

[Apache License 2.0](LICENSE). The `common` library chart is derived from the
Bitnami common chart; see [NOTICE](NOTICE).
