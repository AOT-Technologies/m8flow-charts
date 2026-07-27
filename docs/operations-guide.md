# m8flow-charts — Operations Guide

You're reading this because you own this repo. This is the "know
everything" reference for deploying and operating the m8flow platform via
these Helm charts — what's built, why each fix exists, how to deploy
day-to-day, and what's still open. `README.md` is the terse quick-start;
this is the mental model and the troubleshooting reference behind it.

Last verified end-to-end against the live `demo` namespace on `m8flow-eks`
(`ca-central-1`) on **2026-07-27** — every command in this doc was actually
run, not just written.

---

## 1. What this repo is, and what it isn't

This repo deploys **application workloads** onto an EKS cluster that already
exists. It does not create AWS resources — that's `m8flow-deployment`
(Terraform, branch `eks-infra`). It does not build container images — that's
`m8flow` (the app source repo, which publishes to `docker.io/m8flow/*`).

Given that split:
- If a `helm install` fails with a Kubernetes API error (invalid field,
  missing key, quoting issue) — that's this repo's problem, fix the chart.
- If a pod can't reach RDS/EFS, or an IAM permission is denied — that's
  `m8flow-deployment`'s problem (security groups, IAM policies).
- If a pod starts, pulls its image, and then crashes on an application-level
  error (a Python traceback, a missing system library) — that's `m8flow`'s
  problem, the image itself needs a fix. This repo can't work around a
  broken image with Helm values.

All three of these categories showed up during the first real deployment
pass (2026-07-27) — see §6 and §7 for exactly which.

---

## 2. Current live state

| | |
|---|---|
| Cluster | `m8flow-eks`, `ca-central-1` — `aws eks update-kubeconfig --region ca-central-1 --name m8flow-eks` |
| Namespace | `demo` |
| RDS | `m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432` — databases `m8flow` (backend) and `m8flow_keycloak` (IAM), both already created |
| RDS master password | AWS Secrets Manager — `terraform output -raw rds_master_user_secret_arn` from `m8flow-deployment/envs/shared`, then `aws secretsmanager get-secret-value` |
| Storage class that actually works | `efs-demo` (EFS-backed, dynamic provisioning) |
| Storage class that does NOT work | `gp2` — exists as a StorageClass object but has no EBS CSI driver behind it; any PVC using it hangs `Pending` forever. See §8. |
| Docker org | `docker.io/m8flow/*` — public, 7 repos: `m8flow-backend`, `m8flow-frontend`, `m8flow-keycloak` *(not `keycloak`!)*, `m8flow-connector-proxy`, `mcp-server`, `common`, `m8flow-python-base` |

As of 2026-07-27 (second pass, same day): **all 7 components on the team's
"required" tracking-sheet list are deployed and healthy** —
`m8flow-backend`, `m8flow-connector-proxy`, `m8flow-celery-worker`,
`m8flow-frontend`, `m8flow-iam` (Keycloak), `m8flow-minio`, and
`m8flow-nats-consumer`. Frontend and backend share a real, provisioned AWS
ALB with working path-based routing, verified with actual HTTP traffic
through the ALB itself. None of backend/nats-consumer/celery-worker/iam
were actually blocked by a Docker image bug as first suspected — see §6
for the real root causes (mostly incomplete chart wiring that had simply
never been exercised by a real install before) and §7 for what's genuinely
still open (mostly optional components: celery-flower, and charts that
don't exist yet at all for mcp-server-service/jira-mcp/notification-worker).

Releases currently installed in `demo`, and their real health, as of last
verification — this will go stale, treat it as a snapshot:

```bash
helm list -n demo
kubectl -n demo get pods
```

---

## 3. One-time setup

```bash
aws eks update-kubeconfig --region ca-central-1 --name m8flow-eks
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo update
```

Before installing or upgrading **any** chart in this repo, fetch its
dependency (the shared `common` library chart):

```bash
helm dependency build charts/<chart-name>
```

If you see `the lock file (Chart.lock) is out of sync with the dependencies
file (Chart.yaml)`, use `helm dependency update` instead of `build`. Every
chart except `m8flow-connector-proxy` pulls `common` from
`oci://registry-1.docker.io/m8flow/common`; `connector-proxy` pulls
Bitnami's public `common` chart instead (a real inconsistency in this repo,
not a bug worth "fixing" — it works, just don't assume all charts share the
exact same library version).

---

## 4. Secrets — what exists, where it lives today, and what's missing

**This is the single biggest gap for you to close as maintainer.** During
this first deployment pass, secrets were generated ad hoc and are **not**
stored anywhere durable yet — they only exist in this session's scratchpad
and in the live Kubernetes Secrets themselves. Before this environment is
anything more than a one-off demo, put these somewhere real (AWS Secrets
Manager, following the same pattern `m8flow-deployment` already uses for the
RDS password, is the natural choice).

### `backend.encryptionKey` — the format that actually works

**Do not generate this with `Fernet.generate_key()` or any other pre-encoded
Fernet key.** That was tried on 2026-07-27 and produced a key that passes no
validation until runtime, where it fails with `ValueError: Fernet key must be
32 url-safe base64-encoded bytes` — confusing, because the value *looks*
like a valid Fernet key.

The actual code (`spiffworkflow_backend/config/__init__.py`, `_setup_cipher`)
does this:

```python
app_secret_key = app.config.get("SPIFFWORKFLOW_BACKEND_ENCRYPTION_KEY")
app_secret_key_bytes = app_secret_key.encode()
base64_key = base64.b64encode(app_secret_key_bytes)
fernet_cipher = Fernet(base64_key)
```

It takes a **raw string** and base64-encodes it *itself* before handing it to
`Fernet()`. `Fernet()` requires the decoded result to be exactly 32 bytes —
so the raw string you provide must itself be exactly 32 bytes when UTF-8
encoded. Generate it like this instead:

```bash
openssl rand -hex 16   # 32 hex characters = exactly 32 ASCII bytes
```

On Windows without a POSIX shell, the PowerShell equivalent:

```powershell
$bytes = New-Object byte[] 16
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$key = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ''
```

**This same value must be identical across `m8flow-backend`,
`m8flow-nats-consumer`, `m8flow-celery-worker`, and `m8flow-celery-flower`.**
All four import the same Flask app and may need to decrypt data (e.g. stored
OAuth tokens) that any one of them encrypted — independently-generated keys
per component will silently produce undecryptable data across components.
Generate it once, reuse the same value everywhere via `--set` /
`--set-file`. The same rule applies to `flask.sessionSecretKey` and
`backend.databaseUri` — any value that must be consistent for these
components to interoperate.

What's needed per component:

| Secret | Used by | Currently |
|---|---|---|
| RDS master password | backend DB URI, Keycloak `externalDatabase.password` | AWS Secrets Manager (durable — this one's fine) |
| `backend.encryptionKey` | m8flow-backend, nats-consumer, celery-worker, celery-flower (must be the **same value** across all four — see above) | generated fresh this session (`openssl rand -hex 16`), **not persisted anywhere durable** |
| `flask.sessionSecretKey` | m8flow-backend, nats-consumer, celery-worker, celery-flower (same value across all four) | generated fresh this session, **not persisted** |
| `backend.openIdClientSecretKey` | m8flow-backend, must match Keycloak's `m8flow-backend` client | used the **hardcoded fallback** baked into the custom Keycloak image's entrypoint script (`JXeQExm0JhQPLumgHtIIqf52bDalHz0q`, from `m8flow/docker/keycloak-entrypoint.sh`) — fine for now since nothing overrode it, but fragile: if anyone ever sets `M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET` on the Keycloak deployment, backend and Keycloak will silently disagree |
| MinIO admin credentials | `m8flow-minio` | generated fresh, saved only to local scratchpad |
| `m8flow-nats` `auth.username`/`auth.password` | NATS server + every client via `M8FLOW_NATS_URL` | **Auto-generated by the chart as of 2026-07-27** (`templates/secrets.yaml`, `randAlphaNum 32`, preserved across upgrades via `lookup`) — no manual step needed for the server side. But every *client* chart's `nats.url` must be built as `nats://<user>:<password>@m8flow-nats:4222` (credentials embedded in the URL — `consumer.py`/`publisher.py` call `nats.connect(NATS_URL)` with no separate user/pass args) and kept in sync if the NATS password ever rotates. |

The old ECS deployment (this app's previous home, before this repo existed)
stored equivalent secrets in **SSM Parameter Store, region `us-east-2`**
under `/m8flow/dev/*` and `/m8flow/qa/*` — confirmed still live in that
account. Some of those (encryption key, session key, MinIO creds, Keycloak
admin password) are safe to reuse if you want continuity with the old
environment; the DB-specific ones (`backend/database-uri`,
`keycloak/db-username`, `keycloak/db-password`) are **not** — they point at
the old, now-decommissioned RDS instance, not this one.

---

## 5. Deployment order and exact commands

Dependencies: redis/minio/nats have none. connector-proxy is standalone.
backend needs redis+minio+nats+RDS. nats-consumer/celery-worker/celery-flower
all **import the full backend application internally** (not a lightweight
client — literally `from m8flow_backend.app import app`), so they need the
exact same config surface as backend itself, not just their own
component-specific settings. Keycloak needs RDS. Frontend needs backend.

### redis

```bash
helm dependency build charts/m8flow-redis
helm install m8flow-redis charts/m8flow-redis -n demo \
  --set persistence.storageClass=efs-demo
```

### minio

```bash
helm dependency build charts/m8flow-minio
helm install m8flow-minio charts/m8flow-minio -n demo \
  --set persistence.storageClass=efs-demo \
  --set auth.AdminUsername=<pick one> \
  --set auth.AdminPassword=<pick one> \
  --set fetchUpstream.enabled=false \
  --set processModelsSync.enabled=false \
  --set templateSync.enabled=false \
  --set smtpAttachments.enabled=false \
  --set slackAttachments.enabled=false
```

The five `.enabled=false` flags are load-bearing, not optional cleanup — see
§6, they fail on every fresh install as shipped. `mcInitJob` (bucket
creation) is the one sync job that's actually self-contained; leave it on.
Verify buckets landed:

```bash
kubectl -n demo run mc-check --rm -i --restart=Never \
  --image=minio/mc:RELEASE.2025-02-21T16-00-46Z --command \
  --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"<any-node>"}}}' \
  -- /bin/sh -c 'mc alias set local http://m8flow-minio:9000 <user> "<password>" && mc ls local'
```

### nats

```bash
helm dependency build charts/m8flow-nats
helm install m8flow-nats charts/m8flow-nats -n demo \
  --set persistence.enabled=false
```

`persistence.enabled=false` works around the `volumeClaimTemplates`-on-a-
Deployment bug (§6) — falls back to `emptyDir`, which is fine for a message
broker whose durability guarantees don't extend past this being a `demo`
environment anyway. If NATS message durability across pod restarts actually
matters later, that needs a real structural fix (turn it into a
StatefulSet), not just re-enabling this flag.

### connector-proxy

```bash
helm dependency update charts/m8flow-connector-proxy
helm install m8flow-connector-proxy charts/m8flow-connector-proxy -n demo \
  --set persistence.enabled=false
```

### backend

```bash
helm dependency build charts/m8flow-backend

RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)
ENCRYPTION_KEY=$(openssl rand -hex 16)   # see §4 — must NOT be a pre-encoded Fernet key
SESSION_KEY=$(openssl rand -hex 32)

helm install m8flow-backend charts/m8flow-backend -n demo \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.openIdClientSecretKey="JXeQExm0JhQPLumgHtIIqf52bDalHz0q" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set redis.host="m8flow-redis" \
  --set minio.endpoint="http://m8flow-minio:9000" \
  --set nats.enabled=true \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set processModels.persistence.enabled=false \
  --set templates.persistence.enabled=false
```

**On Git Bash / MSYS on Windows**, prefix any `--set` whose *value* looks like
a path (e.g. `bpmnSpecAbsoluteDir=/app/process_models`) with
`MSYS_NO_PATHCONV=1` — otherwise MSYS silently rewrites `/app/process_models`
into something like `C:/Program Files/Git/app/process_models` before Helm
ever sees it. `--set-file` arguments (the flag's own filename, not the
templated value) are not affected and don't need this.

Confirmed healthy as of 2026-07-27 — see §6 for what was actually wrong
(it was never really the "missing mysqlclient" issue §7 used to describe).

### nats-consumer

**Needs its own full copy of the shared secrets** — `databaseUri`,
`encryptionKey` (same value as backend's), `sessionSecretKey` (same value as
backend's), and `bpmnSpecAbsoluteDir`. A bare `helm install` with only the
NATS-specific fields below will install cleanly but crash-loop at runtime
with a sequence of different missing-config errors (BPMN dir, then
encryption key, then session key, then DB URI) — each fixed one at a time
looks like a chart bug, but it's really just an incomplete install command.
Use the *same* `$ENCRYPTION_KEY`/`$SESSION_KEY`/database URI you used for
backend, not fresh ones:

```bash
helm dependency update charts/m8flow-nats-consumer
helm install m8flow-nats-consumer charts/m8flow-nats-consumer -n demo \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set processModels.persistence.enabled=false \
  --set templates.persistence.enabled=false \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set redis.host="m8flow-redis" \
  --set nats.subject="m8flow.events.>" \
  --set nats.streamName="m8flow-events" \
  --set nats.dedupTTL="86400"
```

`nats.subject`/`nats.streamName` above are reasonable defaults inferred from
the app's own source comments (`m8flow.events.<tenant-slug>.<event-type>`),
not values handed down by the team — confirm these are actually correct
against real usage once someone who knows the intended NATS subject
taxonomy can confirm.

Confirmed healthy as of 2026-07-27 (connects, creates its JetStream stream
and durable consumer, "Consumer loop started").

### celery-worker

Confirmed healthy as of 2026-07-27 — `celery@... ready`, connected to
`redis://m8flow-redis:6379/0`, registered its tasks. This chart had never
been installed before this pass, so it carried a large number of latent
gaps only a real install surfaces (see §6): 11 env vars the Deployment
referenced but that were never defined in `configmap.yaml`/`secrets.yaml`
at all, a duplicate env entry, `extraVolumes` defaulting to PVCs with an
empty `claimName`, an underscore in a volume name, a `containerPorts` vs
`containerPort` typo blocking templating outright, and
`celery.brokerUrl`/`resultBackend` hardcoded to a `redis://redis:6379/0`
hostname that doesn't exist in this environment.

Install needs the *same* shared secrets as backend (§4): same
`backend.encryptionKey`, `flask.sessionSecretKey`, `database.uri` (this
chart's key is `database.uri`, not `backend.databaseUri` like other
charts — an inconsistency worth knowing about, not "fixed" since it's not
wrong, just different), and the same credentialed `nats.url`:

```bash
helm install m8flow-celery-worker charts/m8flow-celery-worker -n demo \
  --set-file database.uri=<path-to-file-with-same-db-uri-as-backend> \
  --set-file backend.encryptionKey=<path-to-file-with-same-key-as-backend> \
  --set-file flask.sessionSecretKey=<path-to-file-with-same-key-as-backend> \
  --set-file nats.url=<path-to-file-with-credentialed-nats-url> \
  --set redis.host="m8flow-redis"
```

celery-worker also runs through `run_m8flow_celery_worker.sh`, which had
the identical `is_running_in_container()` bug described in §7 — already
fixed in `m8flow`'s source; `M8FLOW_BACKEND_USE_UV=false` is now baked into
this chart's `extraEnvVars` default (as it is for backend/nats-consumer),
safe to keep even once a rebuilt image includes the source fix.

### iam (Keycloak)

Confirmed healthy as of 2026-07-27 — real Keycloak 26.6.1 server up, the
`m8flow` realm imported, and a live `HTTP 200` from
`m8flow-iam:6842/realms/m8flow/.well-known/openid-configuration` verified
from another pod. This chart, too, had never been installed before —
unusually gap-ridden even by this repo's standards (§6 has the full list):
no `service.yaml` or `serviceaccount.yaml` at all, two named-template
references to helpers that didn't exist, a StatefulSet selector that
didn't match its own pod template (hard validation error), a `{{-
include }}` trim marker eating a required space and producing invalid
YAML, a UID/GID mismatch (chart defaulted to Bitnami's usual 1001, but
this custom image's actual user is 1000 — copied from Bitnami's own
Keycloak chart along with a `prepareWriteDirs` init container that
targeted `/opt/bitnami/keycloak/*` paths that don't exist in this image at
all, since it's built on the standard upstream Keycloak image instead),
empty `command`/`args` (the custom entrypoint forwards straight to `kc.sh
"$@"` — with nothing, `kc.sh` just prints usage and never starts; needs
`start --import-realm`, and specifically `--import-realm` or the realm
file the entrypoint prepares is silently never imported), an empty
`proxyHeaders` default Keycloak rejects outright, and an
`externalDatabase.user` default (`bn_keycloak`) that doesn't exist on this
repo's RDS instance (only a `postgres` master user was ever created).

```bash
helm dependency update charts/m8flow-iam
helm install m8flow-iam charts/m8flow-iam -n demo \
  --set image.repository=m8flow/m8flow-keycloak \
  --set image.tag=1.0.6-rc \
  --set httpEnabled=true \
  --set externalDatabase.host=m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com \
  --set-file externalDatabase.password=<path-to-file-with-rds-master-password>
```

`image.tag` — check `docker.io/m8flow/m8flow-keycloak` tags for the newest;
`1.0.6-rc` was current as of this writing, not the chart's default
`26.3.3-debian-12-r0`. Admin password is auto-generated by the chart itself
(`common.secrets.passwords.manage`, preserved across upgrades) — no need to
supply one manually; retrieve it from the `KEYCLOAK_ADMIN_PASSWORD` key in
the `m8flow-iam` secret if you need to log in as `user-admin`.

The realm import worked here **without** a real ALB/hostname in place
(`hostnameStrict: false` lets Keycloak resolve dynamically from request
headers) — the earlier assumption that ALB had to exist first for realm
import to produce a working configuration turned out to be overly
cautious. Revisit OAuth redirect URIs once the ALB and frontend exist, but
don't block installing Keycloak on having them first.

### frontend + shared ALB

Confirmed healthy as of 2026-07-27 — **all 7 "required" components on the
team's tracking sheet are now deployed and healthy.** Frontend and backend
share one real, provisioned AWS ALB with path-based routing, verified with
actual HTTP traffic through the ALB itself (not just in-cluster Service
traffic): frontend serves its `index.html` on `/`, backend answers
`{"ok":true,...}` on `/api/v1.0/status`, same hostname, same ALB.

No real domain/Route53 zone exists for this cluster yet, so this uses a
placeholder hostname (`m8flow-demo.internal`) that only resolves via an
explicit `Host` header or `curl --resolve` — there is nothing to fix here,
just be aware you can't type the hostname into a browser directly without
either setting up real DNS or editing your local hosts file to point it at
the ALB's IP.

```bash
NATS_USER=... NATS_PASS=... ENCRYPTION_KEY=... SESSION_KEY=...   # same as backend, see §4/§5

helm install m8flow-frontend charts/m8flow-frontend -n demo \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname=m8flow-demo.internal \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"=m8flow-demo \
  --set backendBaseUrl=/api/v1.0

helm upgrade m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname=m8flow-demo.internal \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"=m8flow-demo
```

`backendBaseUrl=/api/v1.0` is deliberately a **relative** path, not an
absolute URL — the chart's own default
(`https://qa.m8flow.ai/api/v1.0`) is a real external domain left over from
the old ECS deployment, not something that resolves to this cluster.
Since frontend and backend share one ALB, a relative path resolves against
whatever origin the browser actually used to reach the frontend, avoiding
any hardcoded-domain/CORS issue entirely — works regardless of what real
hostname eventually replaces the placeholder above.

**On Git Bash / MSYS on Windows**: `--set backendBaseUrl=/api/v1.0` is
exactly the kind of value MSYS silently rewrites into a Windows path (see
§9) — prefix with `MSYS_NO_PATHCONV=1` or you'll get
`C:/Program Files/Git/api/v1.0` baked into the frontend's rendered HTML
with no error to indicate anything went wrong.

Two real bugs found deploying this (full detail in §6): every chart's
`ingress.yaml` called a `common` library helper
(`common.ingress.supportsIngressClassname`) that was never actually
defined in the published chart — invisible until now because
`ingressClassName` defaulted to empty everywhere, short-circuiting the
call. And backend's default `ingress.path: "/api"` (no wildcard) only
matches the *exact* path `/api` on an AWS ALB, not `/api/anything` — every
real API call silently fell through to frontend's catch-all rule and got
served `index.html` instead of a 404, which is what actually caught this
(a JSON API returning an HTML page is a much louder signal than a normal
error would have been).

### mcp-server-service

Confirmed healthy as of 2026-07-27 — `GET /health` returns 200 on first
try, no restarts. A genuinely new, standalone chart (not an adaptation
like notification-worker was) — this component has its own app, own
Dockerfile, own image, and shares nothing with the backend-family charts
beyond calling backend's own API and using the same Keycloak client.
Built by cloning `charts/m8flow-connector-proxy` (closest existing shape:
standalone, single container, no NATS/Celery/backend-import complexity)
and replacing everything connector-proxy-specific.

```bash
helm dependency update charts/m8flow-mcp-server-service
helm install m8flow-mcp-server-service charts/m8flow-mcp-server-service -n demo \
  --set mcp.m8flowApiUrl="http://m8flow-backend:8000" \
  --set-file mcp.keycloak.clientSecret=<path-to-file-with-same-secret-as-backend>
```

`mcp.keycloak.clientSecret` **must match Keycloak's actual configured
secret for the `m8flow-backend` client** (this MCP server authenticates
as that same OAuth client — there is no separate MCP client in the
realm). Don't assume `backend.openIdClientSecretKey`'s value is
automatically correct without checking — this repo already has one
documented case (§12, Keycloak's redirect URIs) where an env-var value
and Keycloak's actual live configuration silently drifted apart. Verify
directly if in doubt:
```bash
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 --realm master --user super-admin --password <retrieved-per-§12>
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh get clients/<client-id>/client-secret -r m8flow
```
**Careful with that last command** — unlike every other credential
retrieval in this guide, `kcadm.sh get .../client-secret` has no way to
extract just the value field server-side; it prints the whole JSON
response including the secret in plain text to your terminal. Confirmed
in this session (2026-07-27) that this specific value happens to already
be the same one written in plaintext elsewhere in this doc (§4's
hardcoded OIDC fallback), so no new exposure resulted that time — but
don't assume that'll always be true. Redirect to a file you control
instead of letting it print to a shared terminal/log if there's any doubt.

Two real gaps in this component, both cloning artifacts from
connector-proxy, worth knowing about (not chart bugs to "fix" so much as
choices to revisit if this ever needs to be more than internally
reachable):
- **Not exposed externally** (`ingress.enabled: false`, matching
  connector-proxy's own default) — reachable only from inside the
  cluster (`http://m8flow-mcp-server-service:8000`). Fine for now since
  nothing external needs to reach it yet; add it to the shared ALB (or a
  dedicated path/hostname) if a remote MCP client (Cursor, etc.) needs
  external access.
- **`MCP_OIDC_BASE_URL`/`MCP_OIDC_ISSUER_URL` are empty** — required only
  for the browser-based OIDC login flow (one of three auth methods this
  app supports; static bearer token and ROPC username/password are the
  others, both left unconfigured too). Set these to a real public URL
  once/if this component gets external ingress.

### celery-flower

Confirmed healthy as of 2026-07-27 — connected to `redis://m8flow-redis:6379/0`,
sees all registered celery tasks (`Broker: redis://m8flow-redis:6379/0` /
`Connected to redis://...` in its logs). Same shared-secret treatment as
celery-worker:

```bash
helm dependency update charts/m8flow-celery-flower
helm install m8flow-celery-flower charts/m8flow-celery-flower -n demo \
  --set-file database.uri=<path-to-file-with-same-db-uri-as-backend> \
  --set-file backend.encryptionKey=<path-to-file-with-same-key-as-backend> \
  --set-file flask.sessionSecretKey=<path-to-file-with-same-key-as-backend>
```

Found the same class of bug as celery-worker's redis hostname issue, just
three fields this time: `m8flowIam.url`/`hostname` pointed at
`keycloak:8080` (should be `m8flow-iam:6842`), `redis.host` was `redis`
(a *separate* field from `celery.brokerUrl`/`resultBackend`, which someone
had already fixed to the right hostname — just not this one), and
`minio.endpoint` was `http://minio:9000`. All three fixed to the real
`m8flow-*` service names.

Not exposed externally (no ingress wired for it, and its own
`flower.basicAuth` defaults to empty — worth setting a real value before
ever putting this on the shared ALB, since Flower exposes task/worker
internals with no auth by default).

### notification-worker

Confirmed healthy as of 2026-07-27 — connected to NATS, subscribed to
`m8flow.notifications.>`, logs `Notification worker loop started` /
`Sweep loop started (every 60s)`, stable past its first sweep cycle.
**Not a separate service** — reuses the `m8flow-backend` image, just runs
`notification_worker.py` instead of `consumer.py`. Chart was built by
cloning `charts/m8flow-nats-consumer` and fixing what was
worker-specific (full detail in the commit message, short version below).

```bash
helm dependency update charts/m8flow-notification-worker
helm install m8flow-notification-worker charts/m8flow-notification-worker -n demo \
  --set-file backend.databaseUri=<path-to-file-with-same-db-uri-as-backend> \
  --set-file backend.encryptionKey=<path-to-file-with-same-key-as-backend> \
  --set-file flask.sessionSecretKey=<path-to-file-with-same-key-as-backend> \
  --set-file nats.url=<path-to-file-with-credentialed-nats-url> \
  --set redis.host="m8flow-redis" \
  --set backend.swUpgradeDb=true \
  --set backend.m8flowUpgradeDb=true \
  --set processModels.persistence.enabled=false \
  --set templates.persistence.enabled=false
```

Two real, worker-specific findings:

- **`notification_worker.py` doesn't exist in any `m8flow-backend` image
  tag older than `1.0.6-rc`** — checked `1.0.1-rc` through `1.0.5-rc`
  directly by inspecting each image's filesystem
  (`kubectl run ... --image=... --command -- sleep 60`, then `kubectl
  exec ... ls /app/m8flow-nats-consumer/`). Every other backend-family
  component in this environment runs an older tag (`1.0.1-rc`–`1.0.3-rc`)
  where the file genuinely doesn't exist — this isn't a chart config
  issue, don't go looking for one if you hit `python: can't open file
  ...notification_worker.py` on an older tag.
- **That newer image's code expects a `m8flow_external_form_requests`
  table that doesn't exist on this RDS instance** — backend's older image
  never ran the migration that creates it. Fixed by setting
  `backend.swUpgradeDb`/`backend.m8flowUpgradeDb` to `true` for this
  component specifically (both default to `false`, inherited from
  nats-consumer, which relies on backend having already migrated) so it
  runs its own Alembic pass on startup. Alembic migrations are
  version-tracked in the database itself, so having more than one
  component attempt them is safe — each one just sees "nothing new to
  apply" once the first one succeeds.
- Same known `volumeClaimTemplates`-on-a-Deployment bug as
  nats-consumer (§6) — inherited by the clone, worked around the same
  way (`persistence.enabled=false` on `processModels`/`templates`).

---

## 6. Known chart bugs — already fixed, know these before you're surprised by a diff

All fixed on `changes-sethu`, all found by actually deploying (not code
review). If you're reading old history and wondering why some `--set` flag
above looks unnecessary, it's explained here.

| Chart | Bug | Fix |
|---|---|---|
| `m8flow-redis`, `m8flow-minio` | StatefulSet template set `.spec.strategy` (a Deployment-only field) instead of `.spec.updateStrategy` | Renamed the field |
| `m8flow-redis`, `m8flow-minio` | Default `updateStrategy` value was Deployment-shaped (`maxSurge`/`maxUnavailable`) — invalid for a StatefulSet, whose `rollingUpdate` only accepts `partition` | Simplified default to `{type: RollingUpdate}` |
| `m8flow-nats`, `m8flow-connector-proxy`, `m8flow-nats-consumer`, `m8flow-backend` | Deployment template had `.spec.volumeClaimTemplates` (StatefulSet-only field) | Not fixable in place for a Deployment — worked around via `persistence.enabled=false` (falls back to `emptyDir`) |
| `m8flow-minio` | All 6 init/sync Jobs annotated `helm.sh/hook: pre-upgrade` only — none ever ran on a fresh `helm install` | Changed to `post-install,pre-upgrade` |
| `m8flow-minio` `mc-init` job | Shell syntax bug: `MC_SERVICE_URL= "${MINIO_SERVICE_URL}"` — the stray space after `=` makes POSIX shell try to *execute* the URL as a command | Removed the space |
| `m8flow-minio` `mc-init` job | Never had `MINIO_ROOT_USER`/`MINIO_ROOT_PASSWORD`/`MINIO_SERVICE_URL` wired into its own env at all | Wired directly from the chart's own generated Secret + release name — not left to `extraEnvVars`, since this job only ever needs to reach MinIO from the same release |
| `m8flow-minio` (5 jobs: fetchUpstream, processModelsSync, templateSync, smtpAttachments, slackAttachments) | Depend on external source config (`rclone.conf` with real remote credentials, or an undefined initContainer) that nothing in the chart generates — fail on every fresh install | Disabled by default (`enabled=false`); re-enable per-job once real source config exists |
| `m8flow-connector-proxy`, `m8flow-nats-consumer` | ConfigMap `data` had unquoted numeric/boolean values — Kubernetes requires ConfigMap data to be strings | Added `\| quote` |
| `m8flow-connector-proxy`, `m8flow-nats-consumer`, `m8flow-backend` | Volume named with an underscore (`smtp_attachments`, `process_models`) — invalid, Kubernetes object names must be RFC 1123 labels (lowercase alphanumeric + hyphens only) | Renamed to hyphens |
| `m8flow-nats-consumer` | ~300-line env block had 7 fields defined twice — rejected by the API as duplicate keys | Deduplicated |
| `m8flow-nats-consumer` | Referenced `spiffworkflow.authConfigs.zero.internal_uri`, a field that was never meant to exist (only `.one` has an `internal_uri`, by design — matches `m8flow-backend`'s own values.yaml shape) | Removed the stray reference |
| `m8flow-nats-consumer` | `M8FLOW_NATS_URL` defined in the chart's own Secret but never referenced by the Deployment's env list | Added the missing env entry |
| `m8flow-nats-consumer` | `M8FLOW_NATS_DURABLE_NAME` — a required NATS JetStream field, confirmed against the app's own `consumer.py` — missing from the chart entirely (not in values.yaml, configmap, or deployment) | Added across all three |
| Every chart in this repo | `values.yaml` default `image.pullSecrets` was `[""]` — a stray placeholder entry, not an empty list. Renders as `imagePullSecrets: [{}]` (or `[{},{},...]` after repeated upgrades), which silently breaks **every** `kubectl`/Helm strategic-merge operation against that Deployment/StatefulSet from then on (`kubectl set env`, `kubectl rollout restart`, `helm upgrade` without `--server-side`) with `map[] does not contain declared merge key: name` — a very confusing error that has nothing obviously to do with pull secrets. If you hit that error on a resource that predates this fix, `kubectl patch <kind> <name> -n <ns> --type=json -p='[{"op":"remove","path":"/spec/template/spec/imagePullSecrets"}]'` clears the live poisoned entry (chart fix alone doesn't retroactively fix already-applied Secrets/Deployments). | Changed default to `pullSecrets: []` across all 12 charts |
| `m8flow-backend` and 10 other charts (`m8flow-celery-flower/-worker`, `m8flow-connector-proxy`, `m8flow-frontend`, `m8flow-minio`, `m8flow-nats(-consumer/-ui)`, `m8flow-postgresql`, `m8flow-redis`) | `extraEnvVars` rendered via `nindent 8` instead of `nindent 12` in the Deployment/StatefulSet template — lands at the `containers:` list's own indent level instead of nested inside a container's `env:` list, so Helm/K8s parses whatever you pass via `extraEnvVars` as **a second, invalid container** instead of an env var. Latent since these charts were written; only surfaced once `extraEnvVars` was actually used for the first time (to set `M8FLOW_BACKEND_USE_UV=false`, see below). `m8flow-iam` already had `nindent 12` — confirms 12 is correct. | Changed to `nindent 12` everywhere |
| `m8flow-nats-consumer` | `values.yaml` key was `nats.Url` (capital U) but `templates/secrets.yaml` and everyone's install commands naturally try lowercase `nats.url` — silently creates an unused sibling key instead of erroring, so the NATS URL never actually updates no matter what you `--set`. | Renamed to lowercase `nats.url`, matching every other chart's convention |
| `m8flow-nats-consumer` | `values.yaml` defaults for `backend.bpmnSpecAbsoluteDir`, `backend.encryptionKey`, `backend.databaseUri`, `flask.sessionSecretKey` were all `""`, unlike `m8flow-backend`'s chart which has a real default for the BPMN dir. A bare install (without manually passing the same values used for backend) crash-loops through a sequence of different `ConfigurationError`/`KeyError` messages, one per missing field, each looking like a distinct bug. | `bpmnSpecAbsoluteDir` now defaults to `/app/process_models`, matching backend. The others don't have safe defaults (they're secrets) — see §4 and the install command in §5, which now shows the complete required field list explicitly. |
| `m8flow-nats` | Deployment `args` hardcode `--user=$(M8FLOW_NATS_USER) --pass=$(M8FLOW_NATS_PASSWORD)`, but the chart never defined an `env:` block populating those two variables — only the generic `extraEnvVars` escape hatch existed, and nothing used it at install time. Kubernetes leaves `$(VAR)` references **unsubstituted as literal text** when no matching env var exists, so the server was actually authenticating with the literal strings `"$(M8FLOW_NATS_USER)"`/`"$(M8FLOW_NATS_PASSWORD)"` — which no real client could ever match, causing `Authorization Violation` for every connecting client. | Added `templates/secrets.yaml` (auto-generates `auth.username`/`auth.password` via `randAlphaNum 32` on first install, preserved across upgrades via `lookup` so credentials don't rotate on every `helm upgrade`; respects `auth.existingSecret` if you'd rather manage it externally) and wired `M8FLOW_NATS_USER`/`M8FLOW_NATS_PASSWORD` into the Deployment's `env:`. Every client's `nats.url` must now be `nats://<user>:<password>@m8flow-nats:4222` — see §4. |
| `m8flow-celery-worker` | Never installed before this pass — 11 env vars the Deployment referenced (`M8FLOW_NATS_ENABLED`, `REDIS_HOST`, `M8FLOW_DEFAULT_TENANT_ID`, etc.) were never defined in `configmap.yaml`/`secrets.yaml` at all, a duplicate `M8FLOW_BACKEND_RUN_BACKGROUND_SCHEDULER_IN_CREATE_APP` env entry, a `containerPort.enabled` typo (should be `containerPorts`, plural) blocking templating entirely, `extraVolumes` defaulting to PVCs with an empty `claimName`, an underscore in a volume name (`process_models`), and `celery.brokerUrl`/`resultBackend` hardcoded to `redis://redis:6379/0` (wrong hostname for this environment). | Added the missing configmap/secret keys and matching values.yaml fields, deduplicated the env entry, fixed the typo, changed `extraVolumes` to `emptyDir` (matching how this demo runs everywhere else), renamed the volume to `process-models`, fixed the redis hostname to `m8flow-redis` (same fix applied pre-emptively to `m8flow-celery-flower`, not yet installed). |
| `m8flow-iam` | Never installed before this pass — no `service.yaml` or `serviceaccount.yaml` existed at all (chart couldn't have worked even with perfect config), two named-template calls (`m8flow-iam.imagePullSecrets`, `m8flow-iam.image`) to helpers that were never defined, StatefulSet `selector` used `component: keycloak`/`part-of: keycloak` but the pod template's actual labels are `component: m8flow-iam`/`part-of: m8flow` (selector-doesn't-match-template is a hard K8s validation error), `serviceName: {{- include ... }}` — the `-` trim ate the required space producing invalid YAML, `containerSecurityContext`/`podSecurityContext` defaulted to uid/gid 1001 (copied from Bitnami's own Keycloak chart) but this custom image's real user is 1000 (confirmed by inspecting the image), same copy-paste origin left a `defaultInitContainers.prepareWriteDirs` referencing a nonexistent helper and mounting emptyDirs at `/opt/bitnami/keycloak/*` — a path this image doesn't have (it's built on upstream Keycloak's own image layout, `/opt/keycloak`), `command`/`args` both defaulted to `[]` so the custom entrypoint's `kc.sh "$@"` got zero arguments and just printed usage instead of starting, `proxyHeaders` defaulted to `""` which Keycloak rejects outright, and `externalDatabase.user` defaulted to `bn_keycloak`, a role that doesn't exist on this repo's RDS instance. | Authored the two missing template files, defined the two missing helpers, fixed the selector to match the template, removed the errant `-`, changed uid/gid defaults to 1000, disabled the mismatched init container and set `readOnlyRootFilesystem: false`, set `args: [start, --import-realm]`, set `proxyHeaders: xforwarded`, changed `externalDatabase.user` default to `postgres` (matching what backend/nats-consumer already use). |
| Every chart with an `ingress.yaml` (10 charts) | `{{- if and .Values.ingress.ingressClassName (eq "true" (include "common.ingress.supportsIngressClassname" .)) }}` — the `common` library chart (pulled from `oci://registry-1.docker.io/m8flow/common`, v1.0.0) never actually defines `common.ingress.supportsIngressClassname`. Invisible in every chart until now because `ingress.ingressClassName` defaulted to `""` everywhere; Go template's `and` short-circuits on the first falsy operand, so the broken `include` was never actually evaluated. The moment you set a real `ingressClassName` (required for the AWS ALB controller to pick up an Ingress at all), this breaks. | Simplified to `{{- if .Values.ingress.ingressClassName }}` — this cluster has no old-Kubernetes-version case to fall back for, so the version check the helper existed for was never needed here. |
| `m8flow-backend` | Default `ingress.path: "/api"` with `pathType: ImplementationSpecific` produces a literal ALB rule path pattern with no implicit wildcard (unlike `pathType: Prefix`, which AWS's ALB controller does auto-wildcard). The rule matched only the exact path `/api`, so every real API call fell through to the next rule and got served whatever chart shares the ALB's catch-all `/*` rule instead — no error, no 404, just the wrong response. | Changed default to `path: "/api/*"`. |
| `m8flow-iam` | The custom Keycloak entrypoint (`docker/keycloak-entrypoint.sh` in the `m8flow` repo) creates a permanent `super-admin` account in the master realm, falling back to the **literal string `super-admin` for both username and password** if `KEYCLOAK_SUPER_ADMIN_USER`/`_PASSWORD` aren't set — and this chart never set them, so that's exactly what was live after every install. Found by reading the entrypoint script directly, not from any runtime error/warning. | Added `auth.superAdminUser`/`auth.superAdminPassword` values, wired into `secrets.yaml` with the same auto-generate-and-preserve pattern as the rest of this chart's secrets (`common.secrets.passwords.manage`, 16 chars, `failOnNew: false` so it can be added to an already-existing Secret), and into the StatefulSet's `env`. Applied live and confirmed via the entrypoint's own `Set password for super-admin.` log line — retrieve the new credentials per §12. |

---

## 7. Known blockers — outside this repo's power to fix

- ~~`m8flow/m8flow-backend:1.0.3-rc` fails to build `mysqlclient` at container
  startup~~ — **this was misdiagnosed on 2026-07-27 and is now understood and
  fixed; see below.** It looked like a Docker image gap because the
  `mysqlclient` build failure was the visible symptom, but the actual root
  cause was two independent bugs, neither of which required a new image
  build to fix:
  1. `m8flow-backend/bin/run_m8flow_backend.sh`'s `is_running_in_container()`
     checks `/proc/1/cgroup` for the strings `docker`/`containerd`/`kubepods`
     and checks for `/.dockerenv`. On this cluster (containerd + cgroup v2 +
     a private cgroup namespace, the modern kubelet default), neither check
     matches — `/proc/1/cgroup` just reads `0::/` inside the pod, and
     containerd doesn't create `/.dockerenv` (that's Docker-engine-specific).
     So the script wrongly concluded it wasn't in a container, took the
     "local dev" branch, and ran a live `uv sync --all-groups` on every pod
     start — which tried to compile `mysqlclient` from source (an upstream
     `spiffworkflow-backend` dependency, unused by this Postgres-only
     deployment) and failed on a missing/mismatched `pkg-config` name.
     **Fixed in `m8flow`'s source** (`run_m8flow_backend.sh` and
     `run_m8flow_celery_worker.sh`) by also checking
     `KUBERNETES_SERVICE_HOST` (always injected into every pod regardless of
     cgroup version) and `/run/.containerenv`. Until a new image is built
     from that fixed source, every chart in this repo that runs this script
     (`m8flow-backend`, and by extension anything importing its app) sets
     `M8FLOW_BACKEND_USE_UV=false` via `extraEnvVars` as a chart-level
     default — this forces the same correct code path regardless of the
     detection bug, so it's safe to leave in place even after the image is
     rebuilt.
  2. The encryption key format issue described in §4 — unrelated to the
     above, but was masked by it (the pod crashed on the `uv sync`/
     `mysqlclient` failure before it ever reached the code that validates
     the encryption key).

  **Takeaway for next time:** a Python traceback naming a missing system
  library doesn't always mean the *image* is missing that library — check
  whether the failing code path should be running at all first
  (`kubectl logs` shows `uv_runner=true`/`false` in this script's own log
  line at startup; if it says `true` in a real k8s pod, that's the bug, not
  the missing package it then goes looking for).
- **No EBS CSI driver installed on the cluster.** The `gp2` StorageClass
  exists (an EKS default) but nothing serves it — `kubectl get pods -n
  kube-system | grep ebs` returns nothing. Every chart in this repo that
  needs a PVC has to use `efs-demo` instead. If a future workload genuinely
  needs block storage (better fsync/write latency than NFS — matters more
  for something like Postgres or Redis under real load than for this
  `demo`-scale deployment), that's a `m8flow-deployment` Terraform change
  (new IRSA role + Helm-installed EBS CSI driver, same pattern as the
  existing EFS CSI/LB Controller/Cluster Autoscaler roles), not something
  fixable here.
- **`m8flow-mcp-server-service`, `m8flow-jira-mcp`, `m8flow-notification-worker`
  have no Helm chart in this repo at all.** Confirmed via `ls charts/`. The
  app source and Docker image (`docker.io/m8flow/mcp-server`) exist for the
  first one; charts need to be authored from scratch, modeled on the
  existing charts (probably closest to `m8flow-connector-proxy`'s shape —
  standalone service, no special storage needs).

---

## 8. Storage classes

```bash
kubectl get storageclass
```

Only `efs-demo` (EFS-backed, `efs.csi.aws.com`, dynamic provisioning) is
actually functional in this cluster. `gp2` looks present and normal in
`kubectl get storageclass` output but has no controller behind it —
`ProvisioningFailed`/stuck `Pending` PVCs on `gp2` are expected, not a bug to
chase. Always set `persistence.storageClass=efs-demo` explicitly on any
chart with persistence enabled; don't rely on cluster-default behavior.

EFS is NFS under the hood — fine for MinIO/Redis at this scale, but be aware
it has different write/locking characteristics than block storage. If a
component's real production sizing later needs an EBS-backed StorageClass,
that requires provisioning the EBS CSI driver first (see §7).

---

## 9. Troubleshooting patterns

**`helm upgrade --reuse-values` doesn't pick up a chart default you just
changed.** `--reuse-values` reuses the *previous release's fully-resolved
values snapshot* — including every field's default at the time of the
**original install**, not the chart's current `values.yaml`. If you fix a
default (a wrong hostname, a wrong UID, a bad `pullSecrets` entry, an
extra `args` flag) and then `helm upgrade --reuse-values` without also
explicitly `--set`-ing that same field, the live release keeps the old,
broken value — silently, no warning. Hit this repeatedly in this session
(image UID, `imagePullSecrets`, `bpmnSpecAbsoluteDir`, `args`, `redis`
hostnames). Two ways out: pass the corrected value explicitly via `--set`/
`--set-file` alongside `--reuse-values`, or drop `--reuse-values` entirely
and pass every value fresh (safer after a chart-default change, more
typing).

**`INSTALLATION FAILED: ... failed to create typed patch object ... field
not declared in schema`** — a template is setting a field that doesn't exist
on that Kubernetes object kind. Almost always a copy-paste artifact between
Deployment/StatefulSet/Job templates (`.spec.strategy` vs
`.spec.updateStrategy`, `.spec.volumeClaimTemplates` only valid on
StatefulSets). Check the object `kind:` at the top of the template against
the field in question.

**`INSTALLATION FAILED: ... expected string, got &value.valueUnstructured`**
— a ConfigMap `data` field is set to a raw boolean/number instead of a
quoted string. Add `| quote` in the template.

**`INSTALLATION FAILED: ... duplicate entries for key`** — an env block (or
similar list) has the same entry defined twice. For long hand-written env
lists, a quick way to check: `grep -c "^\s*- name: FOO$"` for a suspiciously
common-looking name.

**`Invalid value: "some_name": a lowercase RFC 1123 label must consist
of...`** — a Kubernetes object/volume name has an underscore or uppercase
letter. Object *names* need to be RFC 1123 (`a-z0-9-`); this restriction
does **not** apply to things like `mountPath` or environment variable
*values*, only to Kubernetes-level names — don't over-correct and rename a
literal filesystem path that happens to share the string.

**`CreateContainerConfigError` / `couldn't find key X in ConfigMap/Secret`**
— the Deployment's env list references a key the ConfigMap/Secret template
never actually defines. `kubectl describe pod <pod>` shows the exact missing
key in the Events section. Cross-check the referencing chart's
`templates/configmap.yaml` or `templates/secrets.yaml` for that literal key
name.

**A PVC stuck `Pending` forever** — check `kubectl describe pvc <name>` for
the actual event, don't assume. `WaitForFirstConsumer` + `Pending` briefly
is normal for `Immediate`-mode storage classes; a repeating
`ProvisioningFailed` event means the storage class's controller either isn't
running (`gp2`, see §8) or lacks IAM permission (check CloudTrail for the
exact denied API call — don't guess at IAM policy fixes, `aws cloudtrail
lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=<call>`
will show you the precise `errorMessage`).

**A pod that starts fine, passes health checks, then dies later with an
application-level Python/Java/etc traceback naming a missing native
library** (e.g. `mysqlclient`, `libmysqlclient.so`) — don't assume it's an
image packaging problem before checking whether the failing code path
should even be running. `run_m8flow_backend.sh` logs its own
`uv_runner=true|false` decision on the very first line at startup — if it
says `true` inside a real k8s pod, that's `is_running_in_container()`
misdetecting the container (see §7's rewritten entry) and re-running a full,
unnecessary dependency install at runtime, not a genuinely missing package
in the image. Confirmed on 2026-07-27: what looked exactly like this pattern
was actually two config bugs, not an image bug — see §7.

**`cannot reuse a name that is still in use`** on `helm install` after a
previous attempt failed — the failed release left a record behind. `helm
uninstall <release> -n demo` first, then retry install (not `helm upgrade`,
since nothing installed successfully the first time).

**`map[] does not contain declared merge key: name`** on `kubectl set env`,
`kubectl rollout restart`, or `helm upgrade --server-side=false` against a
Deployment/StatefulSet from this repo — the object has a poisoned
`imagePullSecrets` entry from the `pullSecrets: [""]` chart bug (§6, fixed
going forward, but already-applied objects still have the bad entry baked
in). Clear it once with `kubectl patch <kind> <name> -n <ns> --type=json
-p='[{"op":"remove","path":"/spec/template/spec/imagePullSecrets"}]'`, then
retry — plain `helm upgrade` (server-side apply, the default) tolerates the
poisoned entry with just a warning, so this mostly bites the strategic-merge
codepaths specifically.

**On Windows, using Git Bash/MSYS**: any `--set key=/looks/like/a/path`
where the *value* (not a `--set-file` filename) starts with `/` gets
silently rewritten by MSYS's path-conversion layer before Helm sees it —
`/app/process_models` becomes `C:/Program Files/Git/app/process_models` or
similar. Prefix the command with `MSYS_NO_PATHCONV=1` whenever a `--set`
value happens to look like a Unix path. Symptom if you miss this: the
ConfigMap/Secret ends up holding the mangled Windows path, and the app
raises whatever "path not found"/"config must be set"-style error it has
for that field — nothing about the error mentions Windows or MSYS, so it's
easy to mistake for a chart or app bug.

**`extraEnvVars` results in a Deployment validation error naming a totally
unexpected value as a container `name`** (RFC 1123 label error, or "Required
value" for that phantom container's `image`) — this was a real, latent
`nindent 8` vs `nindent 12` bug in this repo's Deployment templates,
already fixed everywhere (§6). If you see this on a chart from before that
fix, or on a fork/copy of one of these charts, check the `extraEnvVars`
include's `nindent` value against the indentation of the other static
`env:` entries in the same template — they must match.

---

## 10. Day-2 operations

```bash
# Status of everything
helm list -n demo
kubectl -n demo get pods,svc,pvc,ingress

# Logs for a release (most charts: Deployment; redis/minio: StatefulSet)
kubectl -n demo logs deploy/<release-name> --tail=50
kubectl -n demo logs deploy/<release-name> --previous   # if it just crashed

# Upgrade with new values (same flags as install, but only what's changing)
helm upgrade <release-name> charts/<chart-name> -n demo --set some.field=value

# Uninstall (does not delete PVCs by default — check kubectl get pvc after)
helm uninstall <release-name> -n demo

# Re-fetch a chart's dependency after any change to its Chart.yaml
helm dependency build charts/<chart-name>
```

Nothing in this repo automates re-fetching dependencies or re-running
`helm dependency build` — do it explicitly any time `Chart.yaml` changes,
before your next install/upgrade.

---

## 11. Roadmap — what's actually left

**All 7 "required" components are deployed and healthy as of 2026-07-27**
(backend, connector-proxy, celery-worker, frontend, iam/Keycloak, minio,
nats-consumer) — see §2 and §13 for current state and honest gaps. What's
left, roughly in priority order:

1. **Give secrets (§4) a durable home** (AWS Secrets Manager, same pattern
   already used for the RDS password) instead of ad hoc generation held
   only in local scratchpads and live K8s Secrets. See §13 — this is the
   single biggest risk in the current setup.
2. ~~Add TLS to the ALB~~ / ~~decide on a real domain + Route53 record~~ —
   **done 2026-07-27**. `demo.m8flow.ai` is live, ACM-issued cert, HTTP
   redirects to HTTPS, Keycloak's OAuth redirect URIs updated to match.
   `qa.m8flow.ai` (the old ECS deployment, different region) was left
   completely untouched. See §12 for the full setup and §13 for the
   updated assessment.
3. ~~Deploy `celery-flower`~~ — done, confirmed healthy 2026-07-27 (§5/§6).
4. ~~Author a chart for `notification-worker`~~ — done, confirmed healthy
   2026-07-27 (§5/§6/§7). Turned out to just be another entrypoint into
   the same `m8flow-backend` image, not a separate service.
5. ~~Author a Helm chart for `mcp-server-service`~~ — done, confirmed
   healthy 2026-07-27 (§5/§6), `GET /health` returns 200. Not exposed
   externally yet (no ingress wired) — see §5 for what that needs.
   `jira-mcp` has **no image or source at all** yet — nothing to deploy,
   revisit once it exists.
6. Re-enable MinIO's disabled sync jobs (`fetchUpstream`,
   `processModelsSync`, `templateSync`, `smtpAttachments`,
   `slackAttachments`) once real source config (rclone remotes, etc.)
   exists for them.
7. Decide whether NATS needs real persistence (currently `emptyDir` via
   `persistence.enabled=false`) — if message durability across restarts
   matters, that's a structural change (StatefulSet), not a flag flip.
8. Scale beyond `replicaCount: 1` and enable HPA once there's real load to
   justify it — see §13 for exactly what's single-replica right now.
9. NetworkPolicies / namespace isolation, monitoring/alerting, and
   tightening the EKS public endpoint CIDR are `m8flow-deployment`'s
   follow-ups, not this repo's — see that repo's own docs and §13 below.
10. Add a WAF or IP allowlist on the ALB now that `demo.m8flow.ai` is a
   real, memorable hostname rather than an unguessable ALB DNS name.

---

## 12. How to access everything

**As of 2026-07-27, this is done and real** — `demo.m8flow.ai` is a live
Route53 record, TLS is real (ACM-issued cert, HTTP redirects to HTTPS),
and Keycloak's OAuth redirect URIs point at the real domain. No more
placeholder hostname, no more `curl --resolve` needed.

**Frontend (the UI)**: `https://demo.m8flow.ai/`

**Backend API**: `https://demo.m8flow.ai/api/v1.0/status` (health check)
— same ALB, same domain, path-based routing.

`http://demo.m8flow.ai/` redirects to HTTPS automatically
(`alb.ingress.kubernetes.io/ssl-redirect: "443"`).

### How this was set up (reference, already done)

```bash
# 1. Request the cert (ca-central-1 - must match the ALB's region)
aws acm request-certificate --domain-name demo.m8flow.ai --validation-method DNS --region ca-central-1

# 2. DNS-validate it: describe-certificate gives you a CNAME to add to the
#    m8flow.ai zone (Z1034023JNSNU37GIDOT, same AWS account - no cross-account
#    access needed). Validates within a few minutes once the CNAME is live.
aws acm describe-certificate --certificate-arn <arn> --region ca-central-1 \
  --query "Certificate.DomainValidationOptions[0].ResourceRecord"

# 3. Point demo.m8flow.ai at the ALB via a Route53 Alias record (not CNAME -
#    Alias is the correct choice for pointing at an ALB from Route53 in the
#    same account). Needs the ALB's own CanonicalHostedZoneId, not the
#    Route53 zone's ID:
aws elbv2 describe-load-balancers --region ca-central-1 \
  --query "LoadBalancers[?contains(DNSName,'m8flowdemo')].{DNS:DNSName,ZoneId:CanonicalHostedZoneId}"

# 4. Update both ingresses: real hostname, cert ARN, HTTPS listener + redirect
helm upgrade m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set ingress.hostname=demo.m8flow.ai \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"=<cert-arn> \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443"
# (repeat for m8flow-frontend)

# 5. Fix Keycloak's OAuth redirect URIs for the real domain
helm upgrade m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set publicBaseUrl=https://demo.m8flow.ai --set backend.urlForFrontend=https://demo.m8flow.ai
helm upgrade m8flow-iam charts/m8flow-iam -n demo --reuse-values \
  --set m8flowBackendUrl=https://demo.m8flow.ai --set m8flowBackendUrlForFrontend=https://demo.m8flow.ai
```

**Important gotcha hit doing step 5**: the custom Keycloak entrypoint only
applies `M8FLOW_BACKEND_URL`/`M8FLOW_BACKEND_URL_FOR_FRONTEND` to the
realm's redirect URIs during a *fresh* realm import — once the realm
already exists (as ours did, from the original install), Keycloak's own
import skips re-applying anything (`IGNORE_EXISTING` strategy), so setting
these env vars on an already-imported realm has **no effect on the live
client** until you patch it directly:

```bash
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 --realm master --user super-admin --password <retrieved-per-below>
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh get clients -r m8flow -q clientId=m8flow-backend --fields id,redirectUris
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh update clients/<id> -r m8flow \
  -s 'redirectUris=["https://demo.m8flow.ai/*"]'
kubectl exec -n demo m8flow-iam-0 -- /opt/keycloak/bin/kcadm.sh update clients/<id> -r m8flow \
  -s 'attributes."post.logout.redirect.uris"=https://demo.m8flow.ai/*##https://demo.m8flow.ai/*'
```

If you ever recreate this realm from scratch (fresh install, not upgrade),
the env vars alone are sufficient and this manual step isn't needed — it's
only required because we're patching an environment that already existed
before the real domain did.

**Keycloak admin console**: **not currently exposed outside the cluster.**
`m8flow-iam` only has a `ClusterIP` Service (port 6842), no Ingress. To
reach it today:

```bash
kubectl port-forward -n demo svc/m8flow-iam 6842:6842
# then browse http://localhost:6842/
```

Retrieve the admin credentials without ever printing them to a terminal
you don't trust:

```bash
# Bootstrap admin (username "Admin", master realm)
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' | base64 -d
# Permanent super-admin the custom entrypoint also creates (docker/keycloak-entrypoint.sh
# in the m8flow repo) - username defaults to "super-admin", password is now auto-generated
# and stored alongside the rest of this chart's secrets (was a hardcoded "super-admin"/
# "super-admin" literal until this was fixed - see §6 and §13)
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_SUPER_ADMIN_USER}' | base64 -d
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_SUPER_ADMIN_PASSWORD}' | base64 -d
```

If you want it on the shared ALB instead of `port-forward`, add an
`ingress.yaml`-equivalent for `m8flow-iam` (it doesn't have one currently
— unlike every other chart, Keycloak was never given ingress support) with
its own path (e.g. `/auth`) or a separate hostname, sharing the same
`alb.ingress.kubernetes.io/group.name` if you want it on the same ALB.

**MinIO console**: not exposed outside the cluster either — `ClusterIP`
only (ports 9000 API / 9001 console). `kubectl port-forward -n demo
svc/m8flow-minio 9001:9001` and retrieve admin credentials from the
`m8flow-minio` Secret (`kubectl get secret m8flow-minio -n demo -o
jsonpath='{.data}'` to see key names — this repo's docs on MinIO admin
creds are in §4).

**NATS monitoring** (port 8222) and **NATS UI** (`m8flow-nats-ui`, not
currently installed): same pattern, `port-forward` for now.

### Route53 — done, and what was deliberately left alone

`demo.m8flow.ai` is a new record, added 2026-07-27, in the `m8flow.ai`
zone (`Z1034023JNSNU37GIDOT`) — same AWS account as this cluster, no
cross-account access was needed.

**`qa.m8flow.ai` was deliberately never touched.** Confirmed before doing
anything: it's aliased to `m8flow-qa-main-alb-...us-east-2.elb.amazonaws.com`
— the old ECS deployment, live for testing, in a completely different
region (`us-east-2` vs this cluster's `ca-central-1`). Zero overlap with
`demo.m8flow.ai`; nothing here reads, modifies, or depends on it.

---

## 13. Production readiness — an honest assessment

**stable enough to demo reliably, not secure or scalable enough for real
users yet.** Specifics, so you can prioritize:

### Stability

- **Every component is single-replica** (`replicaCount: 1`) with no HPA
  installed (`kubectl get hpa -n demo` → nothing). PodDisruptionBudgets
  exist but with only 1 replica each, they don't meaningfully protect
  against anything — a node drain, a bad node, or a pod eviction is a real
  (if usually brief, ~10-60s) outage for whichever component it hits.
- **RDS is `db.t3.micro`, single-AZ, no read replica** — a genuine single
  point of failure for backend, Keycloak, and by extension everything
  that depends on them. Fine for a demo; would need Multi-AZ + a larger
  instance class before any real usage.
- **Redis and MinIO are also single, in-cluster, non-replicated instances**
  with no backup/snapshot strategy currently in place.
- **Secrets have no durable home** (§4, §11 #1) — if this namespace or
  cluster were ever deleted and recreated, every credential currently in
  play (encryption key, session key, DB passwords used for Keycloak/NATS,
  MinIO admin creds) would need to be regenerated from scratch, and
  anything encrypted with the old `backend.encryptionKey` would become
  permanently undecryptable. This is the single biggest operational risk
  right now, independent of security concerns.
- **No monitoring or alerting** (`m8flow-deployment`'s known gap, still
  open) — nothing pages anyone if a pod starts crash-looping at 2am. You'd
  find out from a user complaint, not from an alert.
- Node capacity is currently generous relative to load (3× `m5.xlarge` =
  12 vCPU / 48GB, actual pod requests sum to roughly 2 vCPU / 4.5GB) — no
  near-term capacity concern, but this hasn't been tested under real
  traffic.

### Security

- ~~Everything is plain HTTP, no TLS~~ — **fixed 2026-07-27**. Real ACM
  cert, HTTPS listener, HTTP→HTTPS redirect, real domain (`demo.m8flow.ai`).
  See §12.
- **The ALB is `internet-facing`** with **no WAF, no IP allowlist**. Now
  that there's a real, memorable hostname instead of an unguessable ALB
  DNS name, this matters more than it did — anyone who knows or guesses
  `demo.m8flow.ai` can reach it. Worth a WAF or IP allowlist before this
  carries anything sensitive.
- **Every application component (backend, nats-consumer, celery-worker,
  Keycloak) connects to RDS as the `postgres` master user** — not a
  scoped, least-privilege role per service. A compromise of any one
  component's environment leaks full database access to everything,
  including the other service's data. Creating dedicated DB roles with
  per-database grants (`m8flow` for backend-family, `m8flow_keycloak` for
  Keycloak) is a real, actionable improvement, independent of the secrets
  storage question.
- **EKS cluster API endpoint is open to `0.0.0.0/0`** (`publicAccessCidrs`)
  — still IAM-gated (you need valid AWS credentials with cluster access
  either way), but the network-level exposure is wider than necessary.
  Known gap from `m8flow-deployment`, not fixed this session.
- **No NetworkPolicies** — every pod in the `demo` namespace can reach
  every other pod (and, depending on VPC routing, potentially pods in
  other namespaces) with no enforced isolation.
- One genuine positive: **EKS secrets (the Kubernetes `Secret` objects in
  etcd) are KMS-encrypted at rest** — confirmed via `aws eks
  describe-cluster --query cluster.encryptionConfig`, a real KMS key is
  configured for the `secrets` resource. That's already done, not a gap.
- **RDS itself is not publicly accessible** (confirmed via `aws rds
  describe-db-instances`) — correctly scoped to VPC-internal access only.
- **Found and fixed while writing this assessment**: Keycloak's custom
  entrypoint creates a permanent `super-admin` account in the master
  realm, and if `KEYCLOAK_SUPER_ADMIN_USER`/`_PASSWORD` aren't set, it
  silently falls back to the literal string `super-admin` for **both**
  username and password. Nothing in this chart ever set those variables,
  so that's exactly what was live. Fixed: chart now auto-generates a real
  16-character password for this account (same `lookup`-preserving
  pattern as the rest of this chart's secrets), applied and confirmed via
  the entrypoint's own `[keycloak-entrypoint] Set password for
  super-admin.` log line. Retrieve it per §12, not documented anywhere
  else. **Worth an explicit callout: read any vendored/custom entrypoint
  script's fallback behavior for credentials, not just its happy path —
  this one only surfaced by reading the script line-by-line, not from any
  error or warning at runtime.**

### Scalability

- No HPA anywhere yet — scaling today means manually changing
  `replicaCount` and re-running `helm upgrade`, not automatic.
- RDS `db.t3.micro` is a real ceiling — this instance class is meant for
  light/dev workloads; expect to need a resize before any meaningful
  concurrent usage.
- EFS (used for `process-models`/`templates` persistence where enabled)
  scales well for shared read/write access across replicas, but has
  higher per-operation latency than block storage (EBS) — matters more
  once there's real throughput, not at demo scale.
- Cluster Autoscaler is already installed (from the original infra build)
  so *node*-level scaling exists; *pod*-level scaling (HPA) does not yet.
- Nothing here is a blocker to scaling later — the architecture (stateless
  app pods behind a shared ALB, external RDS, in-cluster Redis/MinIO/NATS)
  is a reasonable shape to scale from. The gaps above are things nobody
  has needed to fix yet, not structural problems with the design.
