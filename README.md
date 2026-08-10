# m8flow-charts

Helm charts for deploying the m8flow platform onto Kubernetes. This repo owns
**app-layer** deployment only — the AWS/EKS platform itself (VPC, cluster,
RDS, EFS, IAM) lives in [`m8flow-deployment`](https://github.com/AOT-Technologies/m8flow-deployment)
(branch `eks-infra`), and application source lives in
[`m8flow`](https://github.com/AOT-Technologies/m8flow). This repo is the
middle layer: it turns the images that repo builds into running Kubernetes
workloads on the cluster that repo provisions.

Full day-2 operations reference: **[`docs/operations-guide.md`](docs/operations-guide.md)**
— read that before touching anything in a real environment. This file is
just quick-start + orientation.

## Repo layout

```
charts/
├── common/                      # Library chart (Bitnami-style helpers) — not deployable itself, every other chart depends on it
├── m8flow-redis/                # In-cluster cache/broker — no external deps
├── m8flow-minio/                # In-cluster S3-compatible object storage
├── m8flow-nats/                 # In-cluster message broker
├── m8flow-nats-ui/               # NATS monitoring UI (nats-nui/nui) — optional, internal-only
├── m8flow-connector-proxy/      # SMTP/Slack attachment proxy — standalone
├── m8flow-iam/                   # Keycloak (custom m8flow image, realm auto-imported) — install before the backend-family charts
├── m8flow-backend/               # Main API (SpiffWorkflow/Flask) — the "backend-family" charts below all import this app internally
├── m8flow-nats-consumer/         # Consumes NATS events → imports the FULL backend app internally
├── m8flow-celery-worker/         # Async task worker → reuses the backend image
├── m8flow-celery-flower/         # Celery monitoring UI → reuses the backend image
├── m8flow-notification-worker/   # Notification sweep/dispatch → reuses the backend image, cloned from nats-consumer's chart
├── m8flow-mcp-server-service/    # MCP server for AI-agent access to the API — standalone, own image
├── m8flow-frontend/               # React UI — install last, shares the ALB with backend/iam
└── m8flow-postgresql/             # NOT USED in this environment — see below
```

Five charts (`m8flow-backend`, `m8flow-nats-consumer`, `m8flow-celery-worker`,
`m8flow-celery-flower`, `m8flow-notification-worker`) are referred to
throughout the docs as the **"backend-family" charts** — they all boot the
same Flask/SpiffWorkflow application internally (`from m8flow_backend.app
import app`, not a lightweight client), so they share almost their entire
config surface (database URI, encryption key, session key, NATS URL,
Keycloak URLs) and must be kept in lockstep on `image.tag` (see operations
guide §6's Alembic version-skew entry for what happens if they drift).

`m8flow-postgresql` exists in this repo but **is not installed** here — this
environment uses the RDS Postgres instance `m8flow-deployment` provisions
instead (`modules/rds`), with two logical databases (`m8flow`, `m8flow_keycloak`)
on it. Keep this in mind if you ever see it in `charts/` and wonder why it's
never in `helm list` output.

## Prerequisites

```bash
aws eks update-kubeconfig --region ca-central-1 --name m8flow-eks
kubectl config current-context   # should show the m8flow-eks cluster ARN

helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo update
```

Every chart here depends on a `common` library chart pulled from
`oci://registry-1.docker.io/m8flow/common` (or, for `m8flow-connector-proxy`
specifically, `bitnami`'s public `common` chart — it's the one chart that
didn't get migrated to the m8flow-branded library). **Before installing or
upgrading any chart**, fetch its dependency:

```bash
helm dependency build charts/<chart-name>
# or, if you see "lock file out of sync":
helm dependency update charts/<chart-name>
```

## Deployment order

Dependencies matter here — install in this order (full commands with every
required value: `docs/operations-guide.md` §5):

1. **`m8flow-redis`**, **`m8flow-minio`**, **`m8flow-nats`**, **`m8flow-nats-ui`** — no dependencies on each other or anything else
2. **`m8flow-connector-proxy`** — standalone
3. **`m8flow-iam`** (Keycloak) — needs RDS (`m8flow_keycloak` db). **Install before the backend-family charts below** — they auto-detect Keycloak's bootstrap admin credentials from this release's own Secret, and need real Keycloak URLs pointing at a realm that already exists (see operations guide §4a)
4. **`m8flow-backend`** — needs redis, minio, nats, RDS, and `m8flow-iam` all reachable
5. **`m8flow-nats-consumer`**, **`m8flow-celery-worker`**, **`m8flow-celery-flower`**, **`m8flow-notification-worker`** — all import the backend app internally (the "backend-family" charts, see "Repo layout" above), need the exact same config surface as `m8flow-backend` — install backend first so you can point these at the identical secret values
6. **`m8flow-mcp-server-service`** — standalone, needs the Keycloak client secret backend uses
7. **`m8flow-frontend`** — install last; its ALB rule must sort after backend's and iam's more specific paths (operations guide §5's frontend section explains why)