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

## Current status in `demo` (as of 2026-07-30)

**Every chart in this repo is deployed and healthy (15 releases), login
through the real domain (`https://demo.m8flow.ai/`) works end to end, and
app secrets have a durable home outside the cluster.** Getting here found
and fixed 25+ real bugs across every chart in this repo — full root-cause
writeups in `docs/operations-guide.md` §6, every fix is now a chart
*default*, not a live-only `--set` override, and §4a has the complete
"required install-time values, by chart" reference — everything a fresh
install needs to reach this same working state. The headline fix, a 4-bug
chain that broke OAuth login end to end (Alembic migration version-skew
across the backend-family charts, Keycloak advertising unreachable `:6842`
URLs, an nginx sidecar clobbering the ALB's `X-Forwarded-Proto` header, and
an ALB routing gap caused by a `helm upgrade --reuse-values` gotcha) — is
also in §6, with the troubleshooting symptoms it produces in §9.

**2026-07-28**: `m8flow-celery-flower` and `m8flow-mcp-server-service` are
now exposed externally at `https://demo.m8flow.ai/flower/` and `/mcp/`
respectively — getting there found and fixed 4 more real bugs (never
caught before since neither component had a working external ingress
until now): an undefined `common.ingress.supportsPathType` helper present
in **8 charts** (same class as the earlier `supportsIngressClassname`
bug), a hardcoded-wrong nginx `SCRIPT_NAME` on celery-flower, Flower's own
URL-prefix config being wired into the chart but never actually consumed
anywhere, and Flower's basic-auth credential living in a plaintext
ConfigMap instead of a Secret. Also confirmed `cluster-autoscaler` is
correctly installed and functioning (verified via its own logs — properly
evaluating scale-up/down, just floor-blocked at the node group's
`min_size=3`), did a full audit of what uses RDS vs EFS and how EFS
mounting/access-points actually work (§8), and made `m8flow-iam`'s
resource limits explicit instead of silently inheriting a preset whose
own docs say it's "not meant to be used in production." Full detail in
`docs/operations-guide.md` §6/§8/§13.

**2026-07-28, same day**: audited the old ECS reference deployment's EFS
mounts against what this repo actually persists and found `m8flow-backend`,
`m8flow-celery-worker`, `m8flow-nats-consumer` (process_models/templates)
and `m8flow-connector-proxy` (smtp_attachments) were all running on
ephemeral storage — real data (uploaded process models, email attachments)
was being silently lost on every pod restart. Added a second EFS
StorageClass (`efs-demo-static`, static provisioning against 4 new named,
Terraform-managed access points — `m8flow-deployment/k8s/efs-shared-
volumes.yaml`) alongside the existing dynamic one (`efs-demo`, kept for
`m8flow-redis`, the only thing that still needs a private, isolated
volume). Migrated `m8flow-minio` onto it too. Fixing this for real
surfaced 3 more genuine, previously invisible bugs: `m8flow-backend`'s
shared volume mounts were attached to its **nginx sidecar**, not the app
container; `m8flow-backend`/`m8flow-celery-worker` used a `subPath` their
shared PVC-mate `m8flow-nats-consumer` didn't, which — since all three are
supposed to see the same files — meant they'd never actually have; and
`m8flow-connector-proxy`'s mount path didn't match what the app itself
was configured to read from at all. All fixed, all verified with a real
cross-component write-then-read test, not just template review. Also
cleaned up 7 orphaned EFS access points + PVs left behind by earlier
reinstalls. Full writeup in `docs/operations-guide.md` §6/§8.

**2026-07-28, later same day**: cross-referenced the QA ECS reference
deployment's actual task-definition mount points directly and found two
more gaps. First, the shared `process_models`/`templates` mounts fixed
earlier that same day were themselves still wrong — `m8flow-backend`/
`m8flow-celery-worker`/`m8flow-nats-consumer` mounted at
`/app/data/process_models`/`/app/data/templates`, but each app is actually
*configured* to read/write `/app/process_models`/`/app/templates` — one
directory level off. The earlier "verified working" cross-pod write test
had proven the mount was shared, but never proven the app used it, since
it wrote directly into the mount point rather than through the app's own
configured path. Fixed and re-verified at the correct paths. Second, three
access points present in the ECS reference were missing here entirely —
`nats_data`, `nats_ui_data`, `notification_worker_data` — because
`m8flow-nats`/`m8flow-nats-ui` still ran on ephemeral `emptyDir` and
`m8flow-notification-worker` had no persistence wired at all. Added all
three to Terraform (`m8flow-deployment/envs/shared/main.tf`) and to
`k8s/efs-shared-volumes.yaml`, then wired them in — which surfaced a real
chart bug along the way: `m8flow-nats`'s (and identically,
`m8flow-nats-ui`'s) `volumeClaimTemplates` guard checked
`persistence.enabled` alone without also checking `(not
persistence.existingClaim)`, so the block still rendered (empty, but still
present — invalid on a Deployment either way) even with `existingClaim`
set specifically to avoid it; properly fixed rather than left as the
disabled-persistence workaround. `m8flow-notification-worker` needed a
different pattern — one dedicated access point covering two mount paths
(`/data/process_models`, `/data/templates`) — wired as a single PVC
mounted twice with different `subPath` values, and its own
`bpmnSpecAbsoluteDir` corrected to match. All three verified live with
real write/mount tests, not just "pod is Running." Full writeup, plus new
foundational "what is EFS/RDS and how they're used here" sections, in
`docs/operations-guide.md` §6/§8.

**2026-07-29**: fixed the 5 issues found in the testers' smoke-test pass
(process start failing with a Redis `localhost:6379` connection error,
the same instance then rejecting task submission as a downstream symptom,
an empty Connectors page, an empty Template Gallery, plus the master-admin
login fix from the day before) — all traced to the same root cause class:
`backend.celeryBrokerUrl`/`celeryResultBackend`/`connectorProxyUrl`
defaulted to `""`, never `required(...)`-guarded, never set in any install
command, silently falling back to `redis://localhost:6379` (Celery's own
default) or failing every connector-proxy call with no visible error at
all. Also found `m8flow-celery-worker`'s own `connectorProxyUrl` default
pointed at the wrong port (`6844`, nothing listens there — confirmed via a
live connection test; the real port is `8004`), and that the Template
Gallery was empty because `M8FLOW_LOAD_SAMPLE_TEMPLATES` (which loads the
app's own 7 bundled sample templates) was never wired into the chart at
all, not even as an off default.

That prompted a full repo-wide audit for the same bug class — systematically
diffing every `required(...)`-guarded field on `m8flow-backend` against the
same field on its four backend-family siblings, rather than spot-checking.
Found `m8flow-nats-consumer`/`m8flow-notification-worker` were both
missing `required(...)` on `keycloak.url`/`keycloak.hostname`,
`backend.urlForFrontend`, and `openId.clientId`/`serverUrl`/
`clientSecretKey` — confirmed **actively broken in production**, not just
theoretically risky: both pods' logs showed repeated `Connection refused`
errors against `localhost:6842` every time they tried to reconcile the
tenant/organization with Keycloak at startup, meaning that reconciliation
had likely never once succeeded on either component. `m8flow-celery-worker`
had the same gap on `backend.openId.*`/`backend.urlForFrontend`. Also
aligned `encryptionLib`/`wsgiPathPrefix` defaults across all backend-family
charts, which had silently drifted (empty on two charts, correct values
on the other two, despite needing to be identical since they decrypt data
encrypted by each other). All fixed, applied live, and verified via clean
pod logs — including catching a self-inflicted Windows Git Bash/MSYS
path-mangling bug mid-fix (`/api` silently became `C:/Program Files/Git/api`
in one `--set-string`, crash-looping two pods for about a minute before
being caught and corrected). Full writeup in `docs/operations-guide.md` §6.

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
| `m8flow-nats-ui` | ✅ healthy | NATS monitoring UI (`nats-nui/nui`). No deploy-time NATS config needed — connections are added through its own web UI, stored in its own local database, backed by a dedicated EFS volume (`/db`) so saved connections survive a pod restart. As of 2026-07-30, exposed on the shared ALB (`https://demo.m8flow.ai/nats-ui/`) behind HTTP basic auth via a new nginx sidecar (nats-nui has no auth of its own) — `kubectl port-forward` still works too, unauthenticated, for in-cluster debugging. |
| `m8flow-jira-mcp` | ✅ healthy | Installed 2026-07-30. Third-party MCP server (`ghcr.io/sooperset/mcp-atlassian`), internal-only (no public ingress — matches the QA ECS reference, which has no load balancer for it either). `GET /healthz` → 200, Jira Cloud Basic Auth confirmed configured in logs. |
| `m8flow-n8n` | ✅ healthy | Installed 2026-07-30. `docker.n8n.io/n8nio/n8n:2.29.8`, EFS-backed at `/home/node/.n8n` (own dedicated access point on this cluster's shared EFS filesystem — deliberately not the QA ECS deployment's separate one), own dedicated ALB with a real wildcard cert (`*.demo.m8flow.ai`, provisioned same day — the original `demo.m8flow.ai`-only cert doesn't cover a subdomain). Verified `https://n8n.demo.m8flow.ai/` → 200. |

**Every chart in this repo is now deployed and healthy** — 15 releases (every
chart except `m8flow-postgresql`, deliberately unused, see "Repo layout"
above).

**`m8flow-jira-mcp` and `m8flow-n8n`** authored 2026-07-29, installed
2026-07-30 — closing what was previously the last real gap. Cross-referenced
against the QA ECS cluster's actual task definition families — confirmed
these were the only two components running there with no Helm chart here.
Authored against the real live QA task definitions (image, env vars,
secrets, health checks, all read via `aws ecs describe-task-definition`).

**n8n's EFS access point** (`n8n-data`, on this cluster's shared filesystem
`fs-04fbdf8906d3bf3e5`) was added to `m8flow-deployment`'s Terraform
(`envs/shared/main.tf`) and applied via a *targeted* `terraform apply` —
scoped specifically to avoid also pulling in an unrelated EFS-CSI-driver
addon version bump that showed up in the full plan. See
`m8flow-deployment/README.md` for the Terraform side of this.

**Secrets now have a durable home** (AWS Secrets Manager, Terraform-managed
container in `m8flow-deployment`, populated from already-live values — no
rotation). See `docs/operations-guide.md` §4 for the fetch pattern; this
was previously the single biggest operational risk this doc called out.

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
