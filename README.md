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
├── common/                 # Library chart (Bitnami-style helpers) — not deployable itself
├── m8flow-redis/           # In-cluster cache/broker — no external deps
├── m8flow-minio/           # In-cluster S3-compatible object storage
├── m8flow-nats/            # In-cluster message broker
├── m8flow-nats-consumer/   # Consumes NATS events — imports the FULL backend app internally
├── m8flow-connector-proxy/ # SMTP/Slack attachment proxy
├── m8flow-backend/         # Main API (SpiffWorkflow/Flask)
├── m8flow-frontend/        # React UI
├── m8flow-iam/             # Keycloak (custom m8flow image, realm auto-imported)
├── m8flow-celery-worker/   # Async task worker (reuses the backend image)
├── m8flow-celery-flower/   # Celery monitoring UI (reuses the backend image)
└── m8flow-postgresql/      # NOT USED in this environment — see below
```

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

Dependencies matter here — install roughly in this order:

1. **`m8flow-redis`**, **`m8flow-minio`**, **`m8flow-nats`** — no dependencies on each other or anything else
2. **`m8flow-connector-proxy`** — standalone
3. **`m8flow-backend`** — needs redis, minio, nats, and RDS all reachable
4. **`m8flow-nats-consumer`**, **`m8flow-celery-worker`**, **`m8flow-celery-flower`** — all import the backend app internally, need the exact same config surface as `m8flow-backend`
5. **`m8flow-iam`** (Keycloak) — needs RDS (`m8flow_keycloak` db); can technically go in parallel with step 3, but nothing else works end-to-end until it's up and its realm/client secrets match what `m8flow-backend` was given
6. **`m8flow-frontend`** — needs `m8flow-backend` reachable

## Current status in `demo` (as of 2026-07-27, third pass)

**Every component is deployed and healthy, and login through the real
domain (`https://demo.m8flow.ai/`) works end to end.** This pass found and
fixed a 4-bug chain that broke OAuth login end to end (Alembic migration
version-skew across the backend-family charts, Keycloak advertising
unreachable `:6842` URLs, an nginx sidecar clobbering the ALB's
`X-Forwarded-Proto` header, and an ALB routing gap for Keycloak's paths
caused by a `helm upgrade --reuse-values` gotcha) — full root-cause writeup
in `docs/operations-guide.md` §6, and every fix is now a chart *default*,
not a live-only `--set` override. See operations guide §4a for the
complete "required install-time values, by chart" reference — everything a
fresh install needs to reach this same working state.

| Release | Status | Notes |
|---|---|---|
| `m8flow-redis` | ✅ healthy | |
| `m8flow-minio` | ✅ healthy | both buckets confirmed created |
| `m8flow-nats` | ✅ healthy | now with real auth wired (was previously running with unsubstituted `$(M8FLOW_NATS_USER)`/`$(M8FLOW_NATS_PASSWORD)` literal strings as its actual credentials — see operations guide §6) |
| `m8flow-connector-proxy` | ✅ healthy | |
| `m8flow-backend` | ✅ healthy | verified `/api/v1.0/status` returns 200, and full OAuth login through `https://demo.m8flow.ai/` confirmed working end to end in a real browser. **Was never actually an image/mysqlclient bug** — see operations guide §7 for the real root cause (a cgroup v2 container-detection bug in the app's own startup script, plus a malformed encryption key). A later pass found and fixed 3 more bugs specifically breaking login — see §6 |
| `m8flow-nats-consumer` | ✅ healthy | logs "Consumer loop started", subscribed to its JetStream stream. Needed its own copies of several shared secrets the chart's defaults leave empty — see operations guide §5/§6 |
| `m8flow-celery-worker` | ✅ healthy | `celery@... ready`, registered its tasks, connected to `redis://m8flow-redis:6379/0`. Chart had never been installed before — needed extensive gap-filling (11 env vars referenced but never defined, a duplicate env key, broken default PVC volumes, wrong hardcoded redis hostname) |
| `m8flow-iam` (Keycloak) | ✅ healthy | Real Keycloak 26.6.1 server up, `m8flow` realm imported, verified live `HTTP 200` from another pod, and its real ingress (`/realms/*`, `/admin/*`, `/resources/*`, `/robots.txt`) confirmed reachable through the actual ALB — not just in-cluster. Also never installed before — missing Service/ServiceAccount templates entirely, wrong UID (1001 vs the image's actual 1000), missing start args (`kc.sh` needs `start --import-realm` or it just prints usage), wrong DB user default. A later pass found and fixed the wrong `image.repository`/`tag` defaults, `httpEnabled` defaulting false, and the hostname/port-leak + ALB-routing bugs breaking login — see §6 |
| `m8flow-frontend` | ✅ healthy | Deployed behind a shared ALB with backend (path-based: `/api` → backend, `/` → frontend) — verified with real HTTP traffic through the actual provisioned ALB, not just in-cluster Service calls. Found two real bugs doing this: every chart's `ingress.yaml` called an undefined `common` library helper (invisible until a real `ingressClassName` was set), and backend's default `ingress.path: "/api"` had no wildcard, so real API calls were silently served the frontend's `index.html` instead of routing correctly — see operations guide §6 |
| `m8flow-celery-flower` | ✅ healthy | Connected to `redis://m8flow-redis:6379/0`, sees all registered celery tasks. Had the same class of wrong-hostname bug as celery-worker (`keycloak:8080`, `redis`, `minio:9000` instead of the real `m8flow-*` service names) |
| `m8flow-notification-worker` | ✅ healthy | Not a separate service — reuses the `m8flow-backend` image, just runs `notification_worker.py` instead of `consumer.py`. New chart, cloned from `m8flow-nats-consumer`'s. Needed a newer image tag (`1.0.6-rc` — the file doesn't exist in any older tag) and its own DB migration pass (a table its code needs didn't exist yet) — see operations guide §5/§7 |
| `m8flow-mcp-server-service` | ✅ healthy | `GET /health` → 200 on first try. Genuinely new standalone chart (own app, own Dockerfile, own image — `docker.io/m8flow/mcp-server`, not `m8flow/m8flow-mcp` as the app repo's local dev docker-compose might suggest), built from `m8flow-connector-proxy`'s shape. Not exposed externally yet |

**All 7 "required" components plus `celery-flower`, `notification-worker`, and `mcp-server-service` from the optional list are deployed and healthy.**

`m8flow-qa-jira-mcp` has no image or source at all yet — nothing to
deploy, revisit once it exists.

## Quick reference: known chart bugs already fixed here

See `docs/operations-guide.md` §6 for the full list with exact fixes — 25+
across every chart in this repo at this point. The short version, so they
don't surprise you if you're reading a diff: several StatefulSet templates
used Deployment-only fields, several Deployments had a StatefulSet-only
field (`volumeClaimTemplates`) copy-pasted in, a few volumes used invalid
underscore names, `m8flow-minio`'s init jobs never ran on a fresh install
because they were hook-annotated `pre-upgrade` only, every chart's
`image.pullSecrets` default was a stray `[""]` instead of `[]` (which broke
several `kubectl`/Helm operations in a very confusing way — see operations
guide §9), 11 charts' `extraEnvVars` rendered at the wrong YAML indentation,
and `m8flow-nats`'s server was actually running with unsubstituted
`$(VAR)` literal strings as its NATS auth credentials until this pass.

A later pass (same day) found and fixed a 4-bug chain that broke OAuth
login end to end: five backend-family charts' `image.tag` defaults had
drifted apart, so whichever one restarted last crash-looped on an Alembic
migration-history mismatch; Keycloak's `hostnameStrict`/`KC_HOSTNAME`
defaults let it advertise its own unreachable internal port in every OIDC
URL; an nginx sidecar in `m8flow-backend`/`m8flow-celery-flower` was
clobbering the ALB's `X-Forwarded-Proto` header, breaking every
proxy-aware absolute URL the app built; and a `helm upgrade --reuse-values`
gotcha meant a correct ingress-path fix in the chart file never actually
reached the live Ingress, leaving the ALB with zero rules for any Keycloak
path at all. Every fix is a chart default now, not a live-only override —
see operations guide §6 for the full root-cause writeup and §4a for the
complete "required install-time values" reference this pass added.

Two more issues surfaced testing a real login after that fix: `keycloak.
adminUser`/`adminPassword` (Keycloak's master-realm bootstrap admin, not
the OIDC client secret) were never set on any of the five backend-family
charts, failing with a 500 on first realm-provisioning attempt. And the
seeded `m8flow` tenant's `id` never matches Keycloak's own
randomly-generated Organization ID on a fresh install (`401
invalid_tenant`) — not fixable in the app's own baked-in realm-import file,
which this repo doesn't control.

**Rather than just patching those two, this pass automated both away
entirely** — no more manual value copying or post-install steps for either:
the five backend-family charts now auto-detect Keycloak's admin
credentials directly from `m8flow-iam`'s live Secret via Helm's `lookup`
function, and `m8flow-backend` runs a `post-install,post-upgrade` Helm
hook Job that automatically reconciles the tenant/Organization ID mismatch
every time it's installed or upgraded — idempotent, safe, no-op once
synced. Full details in operations guide §4a/§4b, §6, and §7 (which is
honest that the tenant-ID issue is *worked around* here, not *fixed* —
the real fix needs an app-side change, out of this repo's reach).
