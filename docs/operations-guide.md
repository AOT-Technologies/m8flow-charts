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
exists. It does not create AWS resources. It does not build container images.

Given that split:
- If a `helm install` fails with a Kubernetes API error (invalid field,
  missing key, quoting issue) — that's this repo's problem, fix the chart.
- If a pod can't reach RDS/EFS, or an IAM permission is denied — that's
  `m8flow-deployment`'s problem (security groups, IAM policies).
- If a pod starts, pulls its image, and then crashes on an application-level
  error (a Python traceback, a missing system library) — that's `m8flow`'s
  problem, the image itself needs a fix. This repo can't work around a
  broken image with Helm values.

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
| Docker org | `docker.io/m8flow/*` — public, 7 repos: `m8flow-backend`, `m8flow-frontend`, `m8flow-keycloak`, `m8flow-connector-proxy`, `mcp-server`, `common`, `m8flow-python-base` |

As of 2026-07-28: **every component with a chart is
deployed and healthy** (13 releases — every chart in this repo except
`m8flow-postgresql`, deliberately unused), **and login through the
real domain (`https://demo.m8flow.ai/`) works end to end** —
`m8flow-redis`, `m8flow-minio`, `m8flow-nats`, `m8flow-nats-ui`,
`m8flow-connector-proxy`, `m8flow-backend`, `m8flow-celery-worker`,
`m8flow-celery-flower`, `m8flow-frontend`, `m8flow-iam` (Keycloak),
`m8flow-nats-consumer`, `m8flow-notification-worker`, and
`m8flow-mcp-server-service`. Frontend, backend, and Keycloak all share one
real, provisioned AWS ALB (`k8s-m8flowdemo-...`) with working path-based

As of 2026-07-29: two more charts added, `m8flow-jira-mcp` and `m8flow-n8n`
(§5) — cross-referenced against the QA ECS cluster's actual task
definition families (`aws ecs list-task-definition-families`), which
confirmed these were the only two components running in QA with no
corresponding Helm chart here. §13's earlier note that these had "no
image or source at all" is now out of date; both have real, running
images in QA (`docker.n8n.io/n8nio/n8n:2.29.8`, `ghcr.io/sooperset/mcp-atlassian`).

**Update, 2026-07-30**: both installed into the `demo` namespace — **15
releases now deployed and healthy** (every chart in this repo except
`m8flow-postgresql`, deliberately unused). `m8flow-jira-mcp` confirmed
healthy internally (`GET /healthz` → 200, Jira auth configured).
`m8flow-n8n` confirmed healthy and reachable externally
(`https://n8n.demo.m8flow.ai/` → 200, after fixing a cert mismatch found
during this same pass — see §5's `n8n` section). `m8flow-nats-ui` also
gained a real external ingress + basic auth the same day (§5), so the
super-admin UI's NATS tab is now live too.
routing (`/api/*` → backend, `/realms/*` + `/admin/*` + `/resources/*` +
`/robots.txt` → Keycloak, `/*` → frontend), verified with actual browser
traffic. `jira-mcp` and `n8n` have no chart, image, or source anywhere in
any of this project's three repos — nothing to deploy against; not a gap in this repo.

Secrets (§4) also got a durable home — AWS Secrets Manager,
managed as a Terraform-owned container in `m8flow-deployment` repository, populated
from the already-live values (no rotation).

This pass fixed a genuine, 4-bug chain that broke the OAuth login flow
end to end (`SecurityException: Disallowed protocol` → 502 → an ALB
routing gap) — see §6 for the full root-cause writeup of each, and §9 for
the troubleshooting patterns they left behind. Every fix from this pass is
now baked into chart *defaults*, not just live `--set` overrides — a fresh
`helm install` of every chart in this repo, following §5 exactly, should
reach this same working state without hitting any of them again.

**A follow-up pass went further**, after a real login surfaced
two more issues (`401 invalid_tenant`, then a `500` on
`KEYCLOAK_ADMIN_PASSWORD ... must be set for realm creation`) — see §6 for
both root causes. Rather than just fixing the two immediate bugs, this
pass closed the underlying category: **every place this repo previously
needed a value hand-copied between two `helm install` commands, or a
manual post-install step run once by hand, is now either auto-detected in
the chart's own templates (Keycloak's bootstrap admin, via Helm's
`lookup` — §4a) or auto-run as a Helm hook Job (the tenant/Organization ID
sync — §4b).** Combined with §4a's `required(...)` guards (added the
first pass), the intent is that a fresh install now either **works** or
**fails immediately with a specific, actionable error** — never deploys
silently broken and fails later at first real use, which is what every bug
found across both passes actually looked like before being fixed.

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

## 4. Secrets — durable home, and how to fetch them

Every app-level secret that previously
only existed in local scratchpad files and live Kubernetes Secrets now also
lives in AWS Secrets Manager, in `m8flow-deployment` (Terraform), following
the exact same split already used for the RDS master password
(`module.rds`, `manage_master_user_password = true`): **Terraform owns the
container, not the value.** The secret's actual content was set via
`aws secretsmanager put-secret-value` from the already-live, already-working
values — nothing was rotated, nothing was redeployed. See
`m8flow-deployment/envs/shared/app-secrets.tf`.

One consolidated JSON secret, not one-per-value (cheaper, one fetch instead
of many):

```bash
SECRET_ARN=$(cd m8flow-deployment/envs/shared && terraform output -raw app_secrets_arn)
aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" --region ca-central-1 \
  --query SecretString --output text > /tmp/m8flow-app-secrets.json
# then, per value:
ENCRYPTION_KEY=$(python3 -c "import json; print(json.load(open('/tmp/m8flow-app-secrets.json'))['backend_encryption_key'])")
SESSION_KEY=$(python3 -c "import json; print(json.load(open('/tmp/m8flow-app-secrets.json'))['flask_session_secret_key'])")
OIDC_CLIENT_SECRET=$(python3 -c "import json; print(json.load(open('/tmp/m8flow-app-secrets.json'))['backend_openid_client_secret'])")
MINIO_ADMIN_USER=$(python3 -c "import json; print(json.load(open('/tmp/m8flow-app-secrets.json'))['minio_admin_username'])")
MINIO_ADMIN_PASSWORD=$(python3 -c "import json; print(json.load(open('/tmp/m8flow-app-secrets.json'))['minio_admin_password'])")
rm -f /tmp/m8flow-app-secrets.json   # don't leave plaintext secrets sitting on disk longer than needed
```

**Never `echo`/`cat`/print any of these values directly to your terminal**
— write straight to a variable or a short-lived file instead. Every install
command in §5 that used to say `ENCRYPTION_KEY=$(openssl rand -hex 16)` (a
fresh, ungoverned value) now instead fetches from this secret — same
variable names, so the rest of each command is unchanged.

Full key list inside the JSON blob: `backend_encryption_key`,
`flask_session_secret_key`, `backend_openid_client_secret`,
`minio_admin_username`, `minio_admin_password`, `nats_admin_username`,
`nats_admin_password`, `keycloak_bootstrap_admin_username`,
`keycloak_bootstrap_admin_password`, `keycloak_super_admin_username`,
`keycloak_super_admin_password`. The last six (NATS, Keycloak) are also
still auto-generated and self-persisting *within* the cluster (§4a/§6 —
`lookup`-based, survives `helm upgrade`) — the Secrets Manager copy exists
purely as an off-cluster backup for disaster recovery (namespace/cluster
deleted and recreated), not as this repo's day-to-day source for those six;
day-to-day, keep reading them live off `m8flow-nats`/`m8flow-iam`'s own
Secrets as §4a already describes. The first five (encryption key, session
key, OIDC client secret, MinIO creds) **are** the day-to-day source now —
fetch them from Secrets Manager, don't regenerate.

**If you ever need to rotate one of these deliberately**: update the value
in Secrets Manager first (`aws secretsmanager put-secret-value`), then
`helm upgrade` every chart that consumes it with the new value, in the same
pass — a partial rotation (some charts updated, some not) reproduces
exactly the "independently-generated keys silently produce undecryptable
data" failure mode described below, just via a different route.

### `backend.encryptionKey` — the format, if you ever need to rotate it

You shouldn't need to generate a new one for normal operation — fetch the
existing value from Secrets Manager (above). This section is reference for
the one time you deliberately rotate it.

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
encoded. Generate a new one like this if you're deliberately rotating:

```bash
openssl rand -hex 16   # 32 hex characters = exactly 32 ASCII bytes
```

On Windows without a POSIX shell, the PowerShell equivalent:

```powershell
$bytes = New-Object byte[] 16
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$key = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ''
```

Immediately after generating a new one, `aws secretsmanager put-secret-value`
it into the Secrets Manager blob (§4) before rolling it out — don't let the
durable copy and the live value drift apart.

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
| RDS master password | backend DB URI, Keycloak `externalDatabase.password` | AWS Secrets Manager, `rds!db-...` (module.rds output `rds_master_user_secret_arn`) |
| `backend.encryptionKey` | m8flow-backend, nats-consumer, celery-worker, celery-flower (must be the **same value** across all four — see above) | AWS Secrets Manager, `m8flow-shared-app-secrets` → `backend_encryption_key` |
| `flask.sessionSecretKey` | m8flow-backend, nats-consumer, celery-worker, celery-flower (same value across all four) | AWS Secrets Manager, same blob → `flask_session_secret_key` |
| `backend.openIdClientSecretKey` | m8flow-backend, must match Keycloak's `m8flow-backend` client | AWS Secrets Manager, same blob → `backend_openid_client_secret`. Currently the same value as the hardcoded fallback baked into the custom Keycloak image's entrypoint script (`JXeQExm0JhQPLumgHtIIqf52bDalHz0q`, from `m8flow/docker/keycloak-entrypoint.sh`) — fragile if anyone ever sets `M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET` on the Keycloak deployment (backend and Keycloak would silently disagree), but at least now durable and fetchable rather than only living in a hardcoded fallback. |
| MinIO admin credentials | `m8flow-minio` | AWS Secrets Manager, same blob → `minio_admin_username`/`minio_admin_password` |
| `m8flow-nats` `auth.username`/`auth.password` | NATS server + every client via `M8FLOW_NATS_URL` | **Auto-generated by the chart** (`templates/secrets.yaml`, `randAlphaNum 32`, preserved across upgrades via `lookup`) — day-to-day, read live from `m8flow-nats`'s own Secret, not Secrets Manager (§4a already shows the `kubectl get secret m8flow-nats ...` pattern). Also backed up into the same Secrets Manager blob (`nats_admin_username`/`nats_admin_password`) purely for disaster recovery. Every *client* chart's `nats.url` must be built as `nats://<user>:<password>@m8flow-nats:4222` (credentials embedded in the URL — `consumer.py`/`publisher.py` call `nats.connect(NATS_URL)` with no separate user/pass args) and kept in sync if the NATS password ever rotates. |
| Keycloak bootstrap admin (`KEYCLOAK_ADMIN`/`_PASSWORD`) and super-admin (`KEYCLOAK_SUPER_ADMIN_USER`/`_PASSWORD`) | `m8flow-iam`, auto-detected by the five backend-family charts (§4a) | Same pattern as NATS above — day-to-day source is `m8flow-iam`'s own live Secret (auto-generated, `lookup`-preserved); also backed up into the Secrets Manager blob (`keycloak_bootstrap_admin_*`, `keycloak_super_admin_*`) for disaster recovery. |

The old ECS deployment (this app's previous home, before this repo existed)
stored equivalent secrets in **SSM Parameter Store, region `us-east-2`**
under `/m8flow/dev/*` and `/m8flow/qa/*` — confirmed still live in that
account. Some of those (encryption key, session key, MinIO creds, Keycloak
admin password) are safe to reuse if you want continuity with the old
environment; the DB-specific ones (`backend/database-uri`,
`keycloak/db-username`, `keycloak/db-password`) are **not** — they point at
the old, now-decommissioned RDS instance, not this one.

### 4a. Required install-time values, by chart — the complete reference

Every field below is enforced with Helm's `required(...)` as of this pass —
`helm install`/`helm upgrade` fails immediately with the named field and a
one-line hint if you leave any of them unset, rather than deploying
something that only fails later at first real use (exactly what happened
during this pass's login-bug chain — see §6). Fields **not** in this list
already have working defaults; you don't need to pass them for a standard
single-domain install like this one.

Values that must be **byte-identical across every chart listed in the
"shared with" column** are the single most common way to silently break
things — get one of these wrong (typo, regenerated instead of reused) and
the affected component deploys, looks healthy, and fails at first real use,
same as if it were never set at all.

**`m8flow-backend`** (also install into `m8flow-nats-consumer`,
`m8flow-celery-worker`, `m8flow-celery-flower`, `m8flow-notification-worker`
— see their own rows below for which fields specifically):

| Field | Example | Shared with |
|---|---|---|
| `backend.databaseUri` | `postgresql://postgres:<pw>@<rds-host>:5432/m8flow` | all 5 backend-family charts |
| `backend.encryptionKey` | `openssl rand -hex 16` output — see §4 for the exact format | all 5 backend-family charts |
| `backend.openIdServerUrl` | `https://<your-domain>/realms/m8flow` | — |
| `backend.openIdClientId` | `m8flow-backend` | must match a real Keycloak client |
| `backend.openIdClientSecretKey` | Keycloak's `m8flow-backend` client secret | — |
| `backend.urlForFrontend` | `https://<your-domain>` | — |
| `flask.sessionSecretKey` | any strong random string | all 5 backend-family charts |
| `keycloak.url` | `https://<your-domain>` | — |
| `keycloak.hostname` | `https://<your-domain>` | — |
| `nats.url` | `nats://<user>:<pass>@m8flow-nats:4222` (credentials from `m8flow-nats`'s auto-generated Secret — see §4) | all charts that talk to NATS |
| `publicBaseUrl` | `https://<your-domain>` | — |
| `spiffworkflow.backendUrl` | `https://<your-domain>` | — |
| `spiffworkflow.authConfigs.zero.clientId` | `m8flow-backend` | must match a real Keycloak client — same value as `backend.openIdClientId` |
| `spiffworkflow.authConfigs.zero.uri` | `https://<your-domain>/realms/m8flow` | — |
| `spiffworkflow.authConfigs.zero.internalUri` | `http://m8flow-iam:6842/realms/m8flow` | — |
| `spiffworkflow.authConfigs.zero.clientSecret` | same as `backend.openIdClientSecretKey` | — |
| `spiffworkflow.authConfigs.one.uri` | `https://<your-domain>/realms/master` | — |
| `spiffworkflow.authConfigs.one.internalUri` | `http://m8flow-iam:6842/realms/master` | — |
| `ingress.hostname` | your domain, bare (no scheme) | m8flow-iam, m8flow-frontend (same value, same ALB group) |
| `ingress.annotations` (cert ARN, `group.name`, `group.order: "10"`) | see §5's `backend` subsection for the exact block | m8flow-iam (`"20"`), m8flow-frontend (`"100"`) — same `group.name`, ascending `group.order` |

**`m8flow-nats-consumer`, `m8flow-celery-worker`, `m8flow-celery-flower`,
`m8flow-notification-worker`** each need their own copies of:
`backend.databaseUri` (or `database.uri` — field name varies by chart, see
§5), `backend.encryptionKey` (must match backend's exactly),
`flask.sessionSecretKey` (must match backend's exactly), `nats.url` (worker
charts that use NATS only). `redis.host`/`minio.endpoint` now have working
defaults (`m8flow-redis`/`http://m8flow-minio:9000`) and don't need
overriding unless you renamed those releases.

**All five backend-family charts** (`m8flow-backend` plus the four above)
also need `keycloak.adminUser`/`keycloak.adminPassword` (`m8flowIam.adminUser`/
`adminPassword` on `m8flow-celery-worker`/`m8flow-celery-flower`) — **not**
the same thing as `backend.openIdClientSecretKey`. This is Keycloak's own
master-realm bootstrap admin, used for realm/tenant-provisioning Admin API
calls.

**As of this pass, you don't need to set this manually.** Every one of
these five charts' `templates/secrets.yaml` now auto-detects it via Helm's
`lookup` function, reading `m8flow-iam`'s own live Secret directly (works
as long as `m8flow-iam` is installed first, under release name `m8flow-iam`,
in the same namespace — the convention every install command in this guide
already follows). An explicit `keycloak.adminUser`/`adminPassword` value,
if you set one, always takes priority over the auto-detected one. If
`m8flow-iam` isn't installed yet (or under a different release name) and
you didn't set an explicit value, `helm install`/`upgrade` fails with a
clear `required(...)` error rather than deploying with an empty credential.
To retrieve the live value yourself (for verification, or to set it
explicitly):

```bash
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN}' | base64 -d        # username, "Admin" by default
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' | base64 -d  # password, auto-generated
```

Must be identical across all five charts, same rule as `backend.encryptionKey`.

**`m8flow-iam`**:

| Field | Example |
|---|---|
| `externalDatabase.host` | your RDS endpoint |
| `externalDatabase.user` | `postgres` (or your own role) |
| `externalDatabase.password` | RDS master password |
| `ingress.hostname` | same domain as backend/frontend |
| `ingress.annotations` | same ALB group as backend/frontend, `group.order: "20"` |
| `m8flowBackendUrl` | `https://<your-domain>` |
| `m8flowBackendUrlForFrontend` | `https://<your-domain>` |

**`m8flow-frontend`**:

| Field | Example |
|---|---|
| `ingress.hostname` | same domain as backend/iam |
| `ingress.annotations` | same ALB group, `group.order: "100"` (must sort after backend and iam so their more-specific paths win) |

**`m8flow-mcp-server-service`**:

| Field | Example |
|---|---|
| `mcp.keycloak.clientSecret` | the mcp-server-service Keycloak client's secret |

**`m8flow-jira-mcp`**:

| Field | Example |
|---|---|
| `jira.url` | `https://<your-org>.atlassian.net` |
| `jira.username` | the Jira account email used for API auth |
| `jira.apiToken` | Jira API token for `jira.username` — no sensible default, a credential |

**`m8flow-n8n`**: no required fields — `persistence.existingClaim` only
needed if `persistence.enabled=true` (defaults `true`; set `false` for a
non-durable `emptyDir` instead).

**`m8flow-redis`, `m8flow-minio`, `m8flow-nats`, `m8flow-connector-proxy`**:
`persistence.storageClass` — this cluster's default StorageClass (`gp2`) has
no CSI driver behind it and any PVC using it hangs `Pending` forever (see
§7/§8); every chart needing persistent storage here must explicitly set
`persistence.storageClass=efs-demo` (or your own working StorageClass name).
This is a genuine environment fact, not a chart bug — the chart's own
empty-string default (meaning "use the cluster's default StorageClass") is
the normal, safe Helm convention; it's *this cluster* that doesn't have a
working default.

### 4b. Automatic — syncing the seeded tenant to Keycloak's Organization ID

**As of this pass, this is fully automated — no manual step required.**
`m8flow-backend`'s chart now includes a `post-install,post-upgrade` Helm
hook Job (`templates/tenant-sync-job.yaml`, controlled by
`tenantSync.enabled`, on by default) that does exactly what used to be a
manual multi-step process, every time you `helm install`/`helm upgrade
m8flow-backend`.

**Why this exists at all:** the Keycloak realm-import baked into the
`m8flow-keycloak` image creates an Organization named `m8flow` with a
**randomly generated UUID** as its `id` — different every fresh install.
The backend's login flow resolves the tenant for a request from that UUID
(out of the JWT), and looks it up against the `m8flow_tenant` table's
`id`/`slug` columns. The seed migration that creates that row gives it
`id='m8flow'` (a fixed string) — which never matches Keycloak's actual
generated UUID on its own. Without reconciling the two, every real login
(past the Keycloak form itself) fails with `401 invalid_tenant`.

**What the Job actually does**, using credentials it already has as
Secret env vars (no new values to configure):

1. Polls Keycloak's admin API until reachable (handles the Job racing
   Keycloak's own startup).
2. Gets a master-realm admin token and looks up the `m8flow` Organization's
   real `id`.
3. Polls until the `m8flow_tenant` table exists (handles the Job racing
   backend's own first-boot migrations, which is what actually creates
   that table/row).
4. Compares the tenant row's current `id` against Keycloak's — if they
   already match, exits immediately, doing nothing (safe, cheap no-op on
   every subsequent `helm upgrade`).
5. If they don't match: in one transaction, clears any `refresh_token`
   rows referencing the old id (it's an FK target) and updates the tenant
   row's `id` to Keycloak's real value.

Any precondition that isn't met yet (Keycloak unreachable, organization not
found, tenant table/row doesn't exist yet) makes the Job exit `0` (success,
not failure) with a log line explaining what it's still waiting on — it
won't fail your `helm install` over a timing race; it just means the sync
will pick up cleanly on the *next* `helm upgrade` instead. Check its output
any time with:

```bash
kubectl logs -n demo job/m8flow-backend-tenant-sync
```

To disable it (e.g. you're managing tenant seeding a different way):
`--set tenantSync.enabled=false`.

---

## 5. Deployment order and exact commands

**Read §4a first** — every command below only shows the values that don't
already have a working default; §4a has the complete field list per chart,
with explanations, if a command here looks incomplete.

Dependencies: redis/minio/nats have none. connector-proxy is standalone.
`m8flow-iam` needs RDS, and should go in **before** the backend-family
charts now (not "either order," as an earlier pass of this doc said) —
those five charts' Keycloak-admin-credential auto-detection (§4a) and
Keycloak-URL values both assume Keycloak already exists. backend needs
redis+minio+nats+RDS+iam. nats-consumer/celery-worker/celery-flower/
notification-worker all **import the full backend application internally**
(not a lightweight client — literally `from m8flow_backend.app import
app`), so they need the exact same config surface as backend itself, not
just their own component-specific settings — install backend first so you
can point them at the exact same secret values. Frontend needs backend and
iam's ingress rules to exist first for correct ALB rule priority (`§5`'s
frontend section explains why).

Recommended order: **`kubectl apply -f m8flow-deployment/k8s/efs-shared-
volumes.yaml` → redis → minio → nats → nats-ui → connector-proxy → iam →
backend → (nats-consumer, celery-worker, celery-flower,
notification-worker, mcp-server-service, jira-mcp, n8n, in any order) →
frontend**.
`nats-ui` has no dependencies (like redis/minio/nats) — its position in
this order is arbitrary, listed near nats only for readability. `jira-mcp`
and `n8n` are also fully standalone (no dependency on backend, iam, or any
other chart in this repo) — third-party tools running alongside m8flow, not
part of the SpiffArena application itself.

**The `efs-shared-volumes.yaml` apply must come first** — it creates the
`efs-demo-static` StorageClass and the static PVs/PVCs that
`m8flow-minio`, `m8flow-backend`, `m8flow-celery-worker`, `m8flow-nats-
consumer`, and `m8flow-connector-proxy` all bind to via
`existingClaim`/`extraVolumes` (§8 has the full architecture and why). The
file lives in `m8flow-deployment`, not this repo, since it references
Terraform-managed EFS access point IDs (`m8flow-deployment/envs/shared`'s
`terraform output efs_access_points`) — confirm those IDs haven't changed
before reapplying after any EFS Terraform change.

The commands below assume a real domain and ACM cert already exist (§12
covers setting that up once, via Terraform/ACM/Route53 — it's a
prerequisite for these commands, not something they do for you) —
substitute your own domain and certificate ARN throughout.

```bash
export DOMAIN="demo.m8flow.ai"                                                          # your real domain
export CERT_ARN="arn:aws:acm:ca-central-1:653405621825:certificate/cd080fef-15cf-489c-b3bb-ae13e470f5e3"  # your ACM cert ARN, see §12
export ALB_GROUP="m8flow-demo"                                                          # any name; must be identical across backend/iam/frontend
```

**Every command below uses `helm upgrade --install`, not `helm install`.**
This is the standard, idempotent Helm form: installs if the release doesn't
exist, upgrades it if it does — the exact same command works whether you're
a brand-new user doing a first install or a DevOps engineer routinely
updating an already-running release, no need to remember or switch between
two different command forms. It also has a real practical benefit over
plain `helm install`: if a previous attempt failed partway through
(leaving the release in a stuck/failed state), `--install` retries it
gracefully instead of refusing with `cannot reuse a name that is still in
use` (§9).

**`--reuse-values` is included on every command, but never relied on** —
every value a command needs is always passed explicitly via `--set`, the
same discipline this guide has followed throughout. `--reuse-values` is a
no-op on a genuinely fresh install (there's nothing yet to reuse) and, on
an upgrade, only protects against accidentally wiping out some one-off
customization made outside these documented commands (e.g. a manual
`resources.limits` override). It does **not** protect against a brand-new
or changed chart default silently failing to take effect — proven
repeatedly this pass (`image.tag`, `masterAdminClientSync.enabled`,
`processModels.persistence.enabled`, and others all required an explicit
`--set` even after their chart-file default changed, because the value
was already resolved in the release's history). If a chart gains a new
required field or a changed default, the fix is always to add it to the
documented command explicitly — never to assume `--reuse-values` will
pick it up.

**A sharper version of the same trap, confirmed live**: when a chart gains
a brand-new *nested* values block with several sibling fields (e.g.
`adminUiLinks.{natsUiUrl,mcpServerUrl,celeryFlowerUrl}`, all added in one
pass), `--reuse-values` plus a `--set` for *only some* of those siblings
doesn't just leave the omitted ones at their chart-file default — with no
prior history for that whole block to reuse, the omitted keys can be
**absent from the rendered ConfigMap entirely**, not merely empty. If the
Deployment's `env:` unconditionally references that key (as this repo's
charts generally do, no `optional: true`), the pod fails outright with
`CreateContainerConfigError: couldn't find key ... in ConfigMap` — worse
than a stale value, a broken deployment. Hit and fixed live during this
pass on `m8flow-frontend`'s new `adminUiLinks` block and `m8flow-backend`'s
new `authConfigs.*.label` fields. **The rule this proves**: when a chart gains a new nested block
with multiple fields, set every field in that block explicitly, every
time — including ones you want left "empty" (`--set-string
some.newBlock.field=""` is not the same as omitting it).

### redis

```bash
helm dependency build charts/m8flow-redis
helm upgrade --install m8flow-redis charts/m8flow-redis -n demo --reuse-values \
  `# --- Dynamic per-pod EFS volume (efs-demo, NOT efs-demo-static) - isolated, own access point, no existing PVC to reference - see §8 ---` \
  --set persistence.storageClass=efs-demo
```

### minio

**Apply `k8s/efs-shared-volumes.yaml` (from `m8flow-deployment`) first** —
this chart no longer manages its own dynamically-provisioned PVC. Its
StatefulSet's `volumeClaimTemplates` entry generates the name
`minio-data-m8flow-minio-0`; that exact name already exists as a static
PVC (bound to the `efs-demo-static` StorageClass's named `data` access
point, §8) once that file is applied, so the StatefulSet controller
adopts it instead of provisioning a new one — **don't** pass
`persistence.storageClass=efs-demo` anymore, that would try to bind a
*different* (dynamically-provisioned) volume under a name Kubernetes
won't allow re-pointing once bound.

```bash
helm dependency build charts/m8flow-minio
helm upgrade --install m8flow-minio charts/m8flow-minio -n demo --reuse-values \
  `# --- No persistence.existingClaim flag here, unlike every other EFS-backed chart in this guide ---` \
  `# --- The static PVC (minio-data-m8flow-minio-0) is pre-created under the exact name the ---` \
  `# --- StatefulSet's own volumeClaimTemplates would generate, so it's silently ADOPTED - see §8 ---` \
  --set auth.AdminUsername="$MINIO_ADMIN_USER" \
  --set auth.AdminPassword="$MINIO_ADMIN_PASSWORD" \
  --set fetchUpstream.enabled=false \
  --set processModelsSync.enabled=false \
  --set templateSync.enabled=false \
  --set smtpAttachments.enabled=false \
  --set slackAttachments.enabled=false
```

`$MINIO_ADMIN_USER`/`$MINIO_ADMIN_PASSWORD` — fetch from Secrets Manager per
§4, don't invent new ones (this environment's MinIO is already initialized
with the values already in that secret; a fresh pair here would just lock
you out of buckets/data the existing admin account already owns).

The five `.enabled=false` flags are load-bearing, not optional cleanup — see
§6, they fail on every fresh install as shipped. `mcInitJob` (bucket
creation) is the one sync job that's actually self-contained; leave it on
— it's also what (re-)creates the two buckets if you're migrating an
existing install onto the new static PVC rather than installing fresh
(migrating means a genuinely empty volume underneath, so the buckets
need to be created again — MinIO's bucket metadata lives on the data
volume itself, not anywhere else). Verify buckets landed:

```bash
kubectl -n demo run mc-check --rm -i --restart=Never \
  --image=minio/mc:RELEASE.2025-02-21T16-00-46Z --command \
  --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"<any-node>"}}}' \
  -- /bin/sh -c 'mc alias set local http://m8flow-minio:9000 <user> "<password>" && mc ls local'
```

### nats

```bash
helm dependency build charts/m8flow-nats
helm upgrade --install m8flow-nats charts/m8flow-nats -n demo --reuse-values \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-nats-data
```

`persistence.existingClaim` binds to the dedicated, statically-provisioned
`nats_data` EFS volume (§8 — requires `k8s/efs-shared-volumes.yaml` applied
first), mounted at `/data/nats`, matching the ECS reference. This also
sidesteps the `volumeClaimTemplates`-on-a-Deployment bug (§6) entirely —
setting `existingClaim` now correctly skips that block instead of hitting
the invalid-field error. `persistence.enabled=false` (this chart's original
workaround, `emptyDir`) still works if you deliberately don't want message
durability across restarts, but there's no reason to prefer it now.

### connector-proxy

```bash
helm dependency update charts/m8flow-connector-proxy
helm upgrade --install m8flow-connector-proxy charts/m8flow-connector-proxy -n demo --reuse-values \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-smtp-attachments
```

`persistence.existingClaim` binds to the shared, statically-provisioned
`smtp_attachments` EFS volume (§8 — requires `k8s/efs-shared-volumes.yaml`
applied first). `persistence.enabled=false` (this chart's old install
command) genuinely worked, just meant email attachments never survived a
pod restart — don't go back to it without a reason.

### iam (Keycloak)

**Install this before the backend-family charts** — they auto-detect
Keycloak's bootstrap admin credentials from this release's own Secret
(§4a), and need real Keycloak URLs pointing at a realm that already
exists.

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")

helm dependency update charts/m8flow-iam
helm upgrade --install m8flow-iam charts/m8flow-iam -n demo --reuse-values \
  --set externalDatabase.host="m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com" \
  --set-string externalDatabase.password="$RDS_PASSWORD" \
  --set ingress.hostname="$DOMAIN" \
  --set ingressClassName=alb \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="20" \
  --set m8flowBackendUrl="https://$DOMAIN" \
  --set m8flowBackendUrlForFrontend="https://$DOMAIN"
```

That's the complete command — `image.repository`/`tag`, `httpEnabled`,
`hostnameStrict`, `proxyHeaders`, `containerSecurityContext`/
`podSecurityContext` UIDs, and `args` all now have correct working
defaults (§6) and don't need overriding. Admin password is auto-generated
by the chart itself (`common.secrets.passwords.manage`, preserved across
upgrades) — retrieve it with `kubectl get secret m8flow-iam -n demo -o
jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' | base64 -d` (username:
`KEYCLOAK_ADMIN` key, same command). This is also the value the
backend-family charts auto-detect (§4a) — you shouldn't need to copy it
anywhere yourself.

`ingress.path`/`extraPaths` (`/realms/*`, `/admin/*`, `/resources/*`,
`/robots.txt`) and `hostnameStrict: true` are both chart defaults now
(§6) — don't skip verifying them if you're on an older checkout, since a
`helm upgrade --reuse-values` from before this pass won't have picked
either up (see the `--reuse-values` entry in §9).

### backend

**Install `m8flow-iam` first** (above) — this command relies on it for
Keycloak-admin-credential auto-detection.

```bash
helm dependency build charts/m8flow-backend

RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)

# ENCRYPTION_KEY, SESSION_KEY, OIDC_CLIENT_SECRET, MINIO_ADMIN_USER, MINIO_ADMIN_PASSWORD:
# fetch from Secrets Manager per §4 — do not regenerate these, they must match
# what's already live everywhere else that consumes them.

helm upgrade --install m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.openIdClientId="m8flow-backend" \
  --set backend.openIdClientSecretKey="$OIDC_CLIENT_SECRET" \
  --set backend.openIdServerUrl="https://$DOMAIN/realms/m8flow" \
  --set backend.urlForFrontend="https://$DOMAIN" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set keycloak.url="https://$DOMAIN" \
  --set keycloak.hostname="https://$DOMAIN" \
  --set nats.enabled=true \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set publicBaseUrl="https://$DOMAIN" \
  --set spiffworkflow.backendUrl="https://$DOMAIN" \
  --set spiffworkflow.authConfigs.zero.clientId="m8flow-backend" \
  --set spiffworkflow.authConfigs.zero.uri="https://$DOMAIN/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.internalUri="http://m8flow-iam:6842/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  --set spiffworkflow.authConfigs.one.uri="https://$DOMAIN/realms/master" \
  --set spiffworkflow.authConfigs.one.internalUri="http://m8flow-iam:6842/realms/master" \
  `# --- Realm display labels, found missing entirely by a sample.env audit (§6) ---` \
  --set-string spiffworkflow.authConfigs.zero.label="M8Flow Realm" \
  --set-string spiffworkflow.authConfigs.one.label="Master" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="10" \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

`processModels`/`templates.persistence.existingClaim` require `k8s/efs-
shared-volumes.yaml` (from `m8flow-deployment`) applied first — bind to
the same shared, statically-provisioned EFS volumes `m8flow-celery-worker`
and `m8flow-nats-consumer` also mount, so all three see the same files
(§8). Without them, this chart's own default (`processModels.persistence.
enabled`/`templates.persistence.enabled` = `false`) still works, it just
means an ephemeral, private-to-this-pod copy — not shared, not durable.

Not shown above because they already have correct working defaults (§6):
`redis.host` (`m8flow-redis`), `minio.endpoint` (`http://m8flow-minio:9000`),
`ingress.path` (`/api/*`), and — as long as `m8flow-iam` was installed
first, under that exact release name — `keycloak.adminUser`/
`adminPassword` (auto-detected, §4a).

This also fires the tenant-sync hook Job automatically (§4b) — no
follow-up step needed.

**On Git Bash / MSYS on Windows**, prefix any `--set` whose *value* looks like
a path (e.g. `bpmnSpecAbsoluteDir=/app/process_models`) with
`MSYS_NO_PATHCONV=1` — otherwise MSYS silently rewrites `/app/process_models`
into something like `C:/Program Files/Git/app/process_models` before Helm
ever sees it. `--set-file` arguments (the flag's own filename, not the
templated value) are not affected and don't need this.

Confirmed healthy — see §6 for the full chain of what was actually wrong
across this pass and the one before it (it was never really the "missing
mysqlclient" issue §7 used to describe).

### nats-consumer

**Needs its own full copy of the shared secrets** — `databaseUri`,
`encryptionKey` (same value as backend's), `sessionSecretKey` (same value as
backend's), `bpmnSpecAbsoluteDir`, and — as of this pass, newly
`required(...)`-guarded, previously silently empty (§6) — `keycloak.url`/
`keycloak.hostname`, `backend.urlForFrontend`, and `openId.clientId`/
`openId.serverUrl`/`openId.clientSecretKey` (this chart's own OIDC client
config, a *different* key path than `backend.openIdClientId`/
`spiffworkflow.authConfigs.*` — don't confuse the two). A bare `helm install`
with only the NATS-specific fields below will fail fast now (§4a's
`required(...)` guards), rather than installing cleanly and crash-looping
(or, for the newly-guarded fields, silently failing at runtime with
`Connection refused` to `localhost:6842` — see §6) at first real use. Use
the *same* `$ENCRYPTION_KEY`/`$SESSION_KEY`/database URI/`$OIDC_CLIENT_SECRET`/
`$DOMAIN` you used for backend, not fresh ones — `keycloak.adminUser`/
`adminPassword` auto-detect from `m8flow-iam` the same way backend's do
(§4a), no need to pass them:

```bash
helm dependency update charts/m8flow-nats-consumer
helm upgrade --install m8flow-nats-consumer charts/m8flow-nats-consumer -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.urlForFrontend="https://$DOMAIN" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  `# --- Keycloak - required(), previously silently empty, see §6 ---` \
  --set keycloak.url="https://$DOMAIN" \
  --set keycloak.hostname="https://$DOMAIN" \
  --set openId.clientId="m8flow-backend" \
  --set openId.serverUrl="https://$DOMAIN/realms/m8flow" \
  --set openId.clientSecretKey="$OIDC_CLIENT_SECRET" \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

`nats.subject`/`nats.streamName`/`nats.dedupTTL`/`redis.host`/
`backend.encryptionLib`/`spiffworkflow.wsgiPathPrefix` all have correct
working defaults now (§6) and don't need overriding.
`processModels`/`templates.persistence.existingClaim` bind to the same
shared EFS volumes `m8flow-backend`/`m8flow-celery-worker` mount — see the
identical note in `m8flow-backend`'s section above and §8.

**On Git Bash/MSYS on Windows**, prefix any `--set-string` (or `--set`) whose
*value* looks like a Unix path (e.g. `/api`) with `MSYS_NO_PATHCONV=1` —
otherwise MSYS silently rewrites it into something like
`C:/Program Files/Git/api` before Helm ever sees it, which fails at
container startup with `SPIFFWORKFLOW_BACKEND_WSGI_PATH_PREFIX must start
with '/'`. Caught live during this pass — same gotcha already noted for
`m8flow-backend`'s `bpmnSpecAbsoluteDir` in that section above, easy to
forget on a value that doesn't look like a path at first glance.

Confirmed healthy (connects, creates its JetStream stream and durable
consumer, "Consumer loop started"), and confirmed via live logs that
`shared_realm_bootstrap`'s Keycloak Admin API reconciliation no longer
fails with `Connection refused` on startup.

### celery-worker

Confirmed healthy — `celery@... ready`, connected to
`redis://m8flow-redis:6379/0`, registered its tasks.

Install needs the *same* shared secrets as backend (§4a): same
`backend.encryptionKey`, `flask.sessionSecretKey`, `database.uri` (this
chart's key is `database.uri`, not `backend.databaseUri` like other
charts — an inconsistency worth knowing about, not "fixed" since it's not
wrong, just different), and the same credentialed `nats.url`. Same
auto-detection for `m8flowIam.adminUser`/`adminPassword` applies (§4a).

```bash
helm upgrade --install m8flow-celery-worker charts/m8flow-celery-worker -n demo --reuse-values \
  --set database.uri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

Now has real dedicated `processModels`/`templates.persistence` fields, same
shape and same `fail(...)` guard as `m8flow-backend`/`m8flow-nats-consumer`
(§6) — no longer wired via the generic `extraVolumes`/`extraVolumeMounts`
escape hatch. Mount paths (`/app/process_models`/`/app/templates`,
hardcoded in `templates/deployment.yaml`) match what the app itself is
actually configured to read from (`bpmnSpecAbsoluteDir`) — see §6's
mount-path-mismatch bug for why that specific match matters.

`redis.host`/`minio.endpoint` already have correct working defaults.

celery-worker also runs through `run_m8flow_celery_worker.sh`, which had
the identical `is_running_in_container()` bug described in §7 — already
fixed in `m8flow`'s source; `M8FLOW_BACKEND_USE_UV=false` is now baked into
this chart's `extraEnvVars` default (as it is for backend/nats-consumer),
safe to keep even once a rebuilt image includes the source fix.

### frontend + shared ALB

**Install last** — frontend's ALB rule (`group.order: "100"`) must sort
after backend's (`"10"`) and iam's (`"20"`) more-specific paths, or its
catch-all `/*` rule wins first and silently serves the frontend app for
requests meant for the API/Keycloak (§6, §9 — "returns a clean 200 but
it's the wrong app").

```bash
helm dependency build charts/m8flow-frontend
helm upgrade --install m8flow-frontend charts/m8flow-frontend -n demo --reuse-values \
  `# --- Admin-UI feature links: MUST live here, not on m8flow-backend - see §6 for why ---` \
  --set adminUiLinks.mcpServerUrl="https://$DOMAIN/mcp" \
  --set adminUiLinks.celeryFlowerUrl="https://$DOMAIN/flower/" \
  --set adminUiLinks.natsUiUrl="https://$DOMAIN/nats-ui/" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="100"
```

**Update, 2026-07-30**: `adminUiLinks.natsUiUrl` is no longer empty —
`m8flow-nats-ui` now has a real external ingress with basic auth in front
(§5's `nats-ui` section), so the NATS monitoring tab is live at
`https://demo.m8flow.ai/nats-ui/` (credential-gated). Leave it `""` instead
only if you'd rather keep that component internal-only (per the app's own
convention, an empty value hides the tab entirely rather than showing a
broken link) — that was this deployment's original, more conservative
default before basic auth existed to protect it. `mcpServerUrl`/
`celeryFlowerUrl` point at the other real external URLs set up earlier in
this guide (§5's `mcp-server-service`/`celery-flower` sections). **All
three `adminUiLinks.*` fields must be set together, every time this chart
is upgraded** — see the `--reuse-values` warning in §5's intro for why
leaving even one out (to "just leave it as the default") can break the
whole deployment, not just that one field.

These are consumed directly by the frontend container's own entrypoint
script (`m8flow_frontend_entrypoint.sh` in the app repo), which reads
these exact plain env var names off its own pod and injects them into
`window.spiffworkflowFrontendJsenv` inside `index.html` at container
startup — **not** read from `m8flow-backend` at all, and not something
that needs a frontend image rebuild (§6 — a previous pass wired these
fields onto `m8flow-backend`'s chart instead, where the backend app never
reads them, so they silently did nothing).

`backendBaseUrl` doesn't need setting — it now correctly defaults to the
relative path `/api/v1.0` (§6; the chart's old default was a hardcoded
`https://qa.m8flow.ai/api/v1.0`, the old ECS environment's domain).
Deliberately relative, not absolute: since frontend and backend share one
ALB, a relative path resolves against whatever origin the browser actually
used to reach the frontend, avoiding any hardcoded-domain/CORS issue and
working on any domain with zero configuration.

Verify with real HTTP traffic through the ALB, not just in-cluster Service
calls: `https://$DOMAIN/` should serve the frontend, `https://$DOMAIN/api/v1.0/status`
should answer `{"ok":true,...}`, `https://$DOMAIN/admin/` should reach
Keycloak's admin console (§12).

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
helm upgrade --install m8flow-mcp-server-service charts/m8flow-mcp-server-service -n demo --reuse-values \
  --set mcp.keycloak.clientSecret="$OIDC_CLIENT_SECRET" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="40" \
  --set mcp.oidc.baseUrl="https://$DOMAIN/mcp" \
  --set mcp.oidc.issuerUrl="https://$DOMAIN/realms/m8flow"
```

**As of this pass, exposed externally at `https://demo.m8flow.ai/mcp/*`** —
`ingress.enabled` now defaults `true` and `ingress.path` defaults to
`/mcp/*` (was `false`/`/` — see §6). The `/mcp` prefix isn't arbitrary:
the app itself is written expecting to be served under `/mcp` (it
registers `/mcp/health` as an alias alongside bare `/health` in its own
route table — confirmed by reading `m8flow-mcp/src/main.py`), so no
nginx/SCRIPT_NAME prefix-stripping layer is needed here, unlike backend/
celery-flower. Verified live: `curl https://demo.m8flow.ai/mcp/health` →
`{"status":"healthy",...}`.

`mcp.m8flowApiUrl` already defaults to the correct `http://m8flow-backend:8000`.
`mcp.oidc.baseUrl`/`issuerUrl` are now set to real values above, closing
the gap noted below (browser-based OIDC login should work through the new
external ingress; static bearer token and ROPC remain available too).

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

Both gaps previously documented here — no external ingress, empty OIDC
URLs — are now closed (above). Also found and fixed while enabling
ingress on this chart: `templates/ingress.yaml` called an undefined
`common.ingress.supportsPathType` helper, guarding the `pathType:` field —
same class of bug as the earlier `common.ingress.supportsIngressClassname`
gap (§6), and present in **8 charts total** (`celery-worker`,
`connector-proxy`, `mcp-server-service`, `minio`, `nats`,
`nats-consumer`, `notification-worker`, `redis`), all fixed in this pass —
none of them had surfaced this before because none had `ingress.enabled:
true` by default until now.

### jira-mcp

New chart, authored 2026-07-29 by cloning `charts/m8flow-mcp-server-service`
(closest existing shape: standalone MCP server, own secrets.yaml with a
`required(...)` credential, health-checked). Third-party image
(`ghcr.io/sooperset/mcp-atlassian`), not m8flow's own code — exposes Jira
as MCP tools over HTTP for m8flow's own agent/MCP tooling to call.
Every field below (image, port, args, env vars, secret, health check path)
was read directly off the live QA ECS task definition
(`m8flow-qa-jira-mcp:6`) via `aws ecs describe-task-definition`, not
guessed.

```bash
helm dependency update charts/m8flow-jira-mcp
helm upgrade --install m8flow-jira-mcp charts/m8flow-jira-mcp -n demo --reuse-values \
  --set jira.url="https://aottech.atlassian.net" \
  --set jira.username="<jira-account-email>" \
  --set jira.apiToken="$JIRA_API_TOKEN"
```

`JIRA_API_TOKEN` is sourced from AWS SSM Parameter Store in the ECS
reference (`arn:...:parameter/m8flow/qa/jira/api-token`) — fetch it the
same way this guide fetches every other Secrets-Manager-sourced credential
(§4) and pass the raw value via `--set`, don't hardcode it in a file:
```bash
JIRA_API_TOKEN=$(aws ssm get-parameter --region us-east-2 \
  --name /m8flow/qa/jira/api-token --with-decryption \
  --query 'Parameter.Value' --output text)
```

**No public ingress by default** (`ingress.enabled: false`) — matches the
ECS reference exactly: `m8flow-qa-jira-mcp`'s ECS service has no load
balancer at all (confirmed via `aws ecs describe-services`), unlike
`n8n` (own dedicated ALB) or `mcp-server-service` (shared ALB, `/mcp/*`).
This is an internal-only tool meant to be called by other in-cluster
components, not browsed directly. If a real external/internal ingress is
ever needed, set `ingress.enabled=true` plus the usual `ingress.*` flags
(see other sections in this guide for the pattern) — the chart already has
a working `templates/ingress.yaml`, just off by default.

Health check matches ECS's own container healthCheck exactly: `GET
/healthz` on port 8000, `startPeriod: 60s` → `initialDelaySeconds`,
`interval: 15s` → `periodSeconds`, `timeout: 5s`, `retries: 5` →
`failureThreshold`.

### n8n

New chart, authored 2026-07-29 by cloning `charts/m8flow-nats-ui` (closest
existing shape: single-container, public third-party image, EFS-backed
persistence via `persistence.existingClaim`, its own ingress). n8n
(n8n.io) is a workflow-automation engine run alongside m8flow, not part of
the SpiffArena application — same category as running any other
third-party tool in this cluster. Every field below was read directly off
the live QA ECS task definition (`m8flow-qa-n8n:10`) via `aws ecs
describe-task-definition`, not guessed.

```bash
export N8N_CERT_ARN="arn:aws:acm:ca-central-1:653405621825:certificate/11f9ec24-d3e7-44a8-a88e-779e0747b9b6"  # *.demo.m8flow.ai wildcard - see below for why this is NOT $CERT_ARN

helm dependency update charts/m8flow-n8n
helm upgrade --install m8flow-n8n charts/m8flow-n8n -n demo --reuse-values \
  `# --- EFS-backed persistent storage - PV/PVC already created, see below --- ` \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-n8n-data \
  `# --- n8n needs to know its own real external URL, or it assumes localhost:5678 for its editor UI's own REST/telemetry calls ---` \
  --set-string n8n.host="n8n.$DOMAIN" \
  --set-string n8n.protocol="https" \
  --set-string n8n.webhookUrl="https://n8n.$DOMAIN/" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="n8n.$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$N8N_CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]'
```

**Found in a post-deploy browser check, fixed same day**: without `n8n.host`/`n8n.webhookUrl` set, the browser console showed repeated `net::ERR_CONNECTION_REFUSED` against `http://localhost:5678/rest/telemetry/proxy/v1/track` — n8n defaults to its own container-internal address (`localhost:5678`) when computing its editor UI's base URL, and the *browser*, not the pod, tries to reach that address and obviously can't. `WEBHOOK_URL` is the one that actually controls the computed base URL (despite the name — it's not just for webhooks); `N8N_HOST`/`N8N_PROTOCOL` are set too for clarity per n8n's own docs. Also added `n8n.proxyHops: "1"` (`N8N_PROXY_HOPS`) separately — without it, Express logs a real `ValidationError` on every request since it doesn't trust the ALB's `X-Forwarded-For` header, which would also make n8n's own rate-limiter misidentify client IPs. Verified both fixes live: `GET /rest/settings` now reports `https://n8n.demo.m8flow.ai/...` URLs, and the `X-Forwarded-For` warning is gone from the pod's logs.

**Own dedicated ALB, not the shared backend/frontend/iam group** — matches
the ECS reference exactly: `m8flow-qa-n8n` has its own internet-facing ALB
(`m8flow-qa-n8n-alb`), separate from every other component. On the K8s
side this means **not** passing `alb.ingress.kubernetes.io/group.name` (no
`$ALB_GROUP`) — omitting it makes the AWS ALB controller provision a
dedicated ALB for this Ingress alone, rather than joining the shared one.
`ingress.hostname` above uses a subdomain (`n8n.$DOMAIN`) as one
reasonable option matching "its own ALB" — substitute whatever real
hostname/DNS record you actually want to point at it.

**A real bug from the first live install, found and fixed same-day**: the
command above originally used `$CERT_ARN` (the same cert as
`demo.m8flow.ai`'s shared ALB) — this cert's only SAN is `demo.m8flow.ai`
itself, **not** `n8n.demo.m8flow.ai`, so the browser showed
`NET::ERR_CERT_COMMON_NAME_INVALID` (confirmed via `aws acm
describe-certificate`'s `SubjectAlternativeNames`, which listed only the
one bare domain). DNS itself was fine — `n8n.demo.m8flow.ai` already
correctly resolved to this chart's own dedicated ALB (a pre-existing
Route53 A/alias record, not created by this pass — see
`m8flow-deployment/README.md`'s Route53/ACM section). Fixed by requesting
a new **wildcard** cert for `*.demo.m8flow.ai` (DNS-validated via a
Route53 CNAME, `ISSUED` within minutes) rather than another single-domain
one — covers this subdomain and any future subdomain-based component
without needing its own cert issuance round-trip. Verified live: `curl
-I https://n8n.demo.m8flow.ai/` → `200`, and `openssl s_client` confirms
the presented cert's SAN is `*.demo.m8flow.ai`. **Like the original
`demo.m8flow.ai` cert, this wildcard one was created directly via AWS CLI,
not through `m8flow-deployment`'s Terraform** — same known gap, see that
repo's README.

EFS: deliberately **not** reusing the QA ECS task's own dedicated
filesystem (`fsap-09c6ef00f8eae907d` on `fs-061a7c45a12a5cfb6`) — that's a
separate environment with no reason to share storage with this one.
Instead this follows the cluster's own standard shared-filesystem/
dedicated-access-point convention (§8, same pattern as
`nats-data`/`nats-ui-data`): a new access point `demo-n8n-data`
(`fsap-04b445cb17894ac22`, path `/demo/n8n_data`, uid/gid 1000 — same
fixed POSIX identity every access point in this repo uses) was added to
`m8flow-deployment/envs/shared/main.tf`'s `shared_efs_access_points` and
applied via `terraform apply` (2026-07-29), then a matching PV/PVC pair
(`m8flow-demo-n8n-data`) added to `k8s/efs-shared-volumes.yaml` and
applied — confirmed `Bound` via `kubectl get pvc m8flow-demo-n8n-data -n
demo`. Mounted at `/home/node/.n8n`, matching the ECS task's own mount
path. Leave `persistence.enabled=false` instead for a non-durable
`emptyDir` if durability isn't needed (workflow definitions and execution
history won't survive a pod restart).

No secrets — the ECS task definition has none (`N8N_RUNNERS_ENABLED`/
`N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS` are the only two env vars, both
plain config, already the chart's defaults).

### celery-flower

Confirmed healthy — connected to `redis://m8flow-redis:6379/0`, sees all
registered celery tasks. Same shared-secret treatment as celery-worker
(`m8flowIam.adminPassword` auto-detects, §4a):

```bash
helm dependency update charts/m8flow-celery-flower
helm upgrade --install m8flow-celery-flower charts/m8flow-celery-flower -n demo --reuse-values \
  --set database.uri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="30"
```

`redis.host`, `minio.endpoint`, and `m8flowIam.url`/`hostname` all have
correct working defaults now.

**As of this pass, exposed externally at `https://demo.m8flow.ai/flower/*`**
(`ingress.enabled` already defaulted `true` in this chart, just never
wired to the real ALB before). `flower.basicAuth` is now
auto-generated-and-preserved (same `common.secrets.passwords.manage`
pattern used for Keycloak's/NATS's credentials) and stored in the
Secret, not the ConfigMap — retrieve it with:

```bash
kubectl get secret m8flow-celery-flower -n demo -o jsonpath='{.data.M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH}' | base64 -d
```

Getting this component to actually work behind the ALB surfaced two more
real, previously-invisible bugs (never caught because it was never
reachable from outside the cluster before):

- **nginx sidecar's `SCRIPT_NAME` was hardcoded to `/docapi`** — copy-paste
  residue unrelated to Flower, should have been `/flower` (matching
  Flower's own `--url_prefix`). Flask-family apps use `SCRIPT_NAME` to
  build self-referential URLs (redirects, asset links); the wrong value
  wouldn't have broken the bare landing page but would break navigation
  the moment you clicked into anything.
- **`M8FLOW_BACKEND_CELERY_FLOWER_URL_PREFIX` is wired into this chart's
  config but never actually consumed anywhere** — `m8flow-backend/bin/
  run_m8flow_celery_worker.sh`'s `flower_args` never adds a `--url_prefix`
  flag despite this env var existing, and Flower doesn't recognize that
  variable name on its own (its own convention is `FLOWER_*`, e.g.
  `FLOWER_URL_PREFIX`, not `M8FLOW_BACKEND_CELERY_FLOWER_URL_PREFIX`).
  Without a working prefix, Flower serves at its own root regardless of
  what path nginx proxies from — every route under `/flower/*` 404'd
  except the bare prefix itself. **Fixed at the chart level** by also
  setting `FLOWER_URL_PREFIX` (Flower's own native env var — its Tornado
  app reads this directly, independent of the wrapper script) to the same
  value as the existing `celery.flower.urlPrefix`. The real fix — adding
  `--url_prefix` to the wrapper script — is an app-repo change, out of
  reach here; this chart-level workaround is a complete, working fix on
  its own, not a stopgap.

### notification-worker

Confirmed healthy — connected to NATS, subscribed to
`m8flow.notifications.>`, logs `Notification worker loop started` /
`Sweep loop started (every 60s)`, stable past its first sweep cycle.
**Not a separate service** — reuses the `m8flow-backend` image, just runs
`notification_worker.py` instead of `consumer.py`. Chart was built by
cloning `charts/m8flow-nats-consumer` and fixing what was worker-specific.

```bash
helm dependency update charts/m8flow-notification-worker
helm upgrade --install m8flow-notification-worker charts/m8flow-notification-worker -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.urlForFrontend="https://$DOMAIN" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  `# --- Keycloak - required(), previously silently empty, see §6 ---` \
  --set keycloak.url="https://$DOMAIN" \
  --set keycloak.hostname="https://$DOMAIN" \
  --set openId.clientId="m8flow-backend" \
  --set openId.serverUrl="https://$DOMAIN/realms/m8flow" \
  --set openId.clientSecretKey="$OIDC_CLIENT_SECRET" \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 --- (single dedicated PVC, split via subPath - see below)` \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string processModels.persistence.subPath=process_models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string templates.persistence.subPath=templates
```

`redis.host`, `backend.encryptionLib`, `spiffworkflow.wsgiPathPrefix`, and
`backend.swUpgradeDb`/`m8flowUpgradeDb` (`true` by default now) have
correct working defaults. `processModels`/`templates` persistence must be
set explicitly — both point at the **same** dedicated PVC
(`m8flow-demo-notification-worker-data`, requires
`k8s/efs-shared-volumes.yaml` applied first) since this component only has
one dedicated EFS access point on ECS, split via `subPath` into
`/data/process_models` and `/data/templates` (§8).

**On Git Bash/MSYS on Windows**, prefix any `--set`/`--set-string` whose
*value* looks like a Unix path (e.g. `/api`, `https://.../realms/m8flow`
is fine — it's not path-*shaped* at the point MSYS inspects it, but a bare
`/api` is) with `MSYS_NO_PATHCONV=1` — see the identical note in
`nats-consumer`'s section above for the exact failure this causes.

Two real, worker-specific findings from originally standing this component
up (both fixed, kept for context):

- **`notification_worker.py` doesn't exist in `m8flow-backend` image tags
  older than `1.0.6-rc`** — checked `1.0.1-rc` through `1.0.5-rc` directly
  by inspecting each image's filesystem (`kubectl run ... --image=... --
  command -- sleep 60`, then `kubectl exec ... ls /app/m8flow-nats-consumer/`).
  No longer a live concern — every backend-family chart now defaults to
  `1.0.6-rc` (§6, the Alembic version-skew fix), but if you ever pin an
  older tag on just this one component, this is why it'll fail.
- **That image's code expects a `m8flow_external_form_requests` table** —
  needs its own Alembic pass to create it if the DB doesn't have it yet.
  `backend.swUpgradeDb`/`backend.m8flowUpgradeDb` now default to `true` on
  this chart specifically (unlike nats-consumer's `false`, which relies on
  backend having already migrated) so it always runs its own migration
  check on startup. Alembic migrations are version-tracked in the database
  itself, so having more than one component attempt them is safe — each
  one just sees "nothing new to apply" once the first one succeeds.

### nats-ui

Confirmed healthy. This is `nats-nui/nui`, a generic open-source NATS
monitoring tool — unlike every other chart in this repo, it takes **no
NATS connection config at deploy time at all**; you add a server
connection through its own web UI after logging in, and it persists that
in its own local (BadgerDB) storage, not a Kubernetes Secret this repo
manages.

As of 2026-07-30, **exposed on the shared ALB with HTTP basic auth in
front** (`https://demo.m8flow.ai/nats-ui/`), closing the gap that kept the
super-admin UI's NATS tab hidden (`adminUiLinks.natsUiUrl` was empty by
design until this point — see §6's `m8flow-frontend` bugs and the "NATS
UI exposure" discussion earlier this session). nats-nui has **no
authentication of its own** — unlike `m8flow-celery-flower`'s Flower app
(which has a real `--basic-auth` flag), so this chart now runs an nginx
sidecar in front of it purely to add that missing auth layer, generating
its own htpasswd file at pod startup via an `httpd:2.4-alpine`
initContainer (Helm's own template functions can't produce bcrypt/crypt
hashes, so this can't be done in pure Helm templating).

```bash
helm dependency build charts/m8flow-nats-ui
helm upgrade --install m8flow-nats-ui charts/m8flow-nats-ui -n demo --reuse-values \
  `# --- EFS-backed persistent storage - requires k8s/efs-shared-volumes.yaml applied first, see §8 ---` \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-nats-ui-data \
  `# --- New nested blocks (auth/htpasswdImage/ExtraContainer.image/containerPorts.proxy/service.ports[1]) added 2026-07-30 - ---` \
  `# --- --reuse-values will NOT pick these up on a release that predates them; set every sibling explicitly, every time, ---` \
  `# --- exactly the nested-block gotcha documented at the top of this section - see the full first-install command below. ---` \
  --set-string auth.username="admin" \
  --set-string auth.password="" \
  --set-string htpasswdImage.registry="docker.io" --set-string htpasswdImage.repository="httpd" --set-string htpasswdImage.tag="2.4-alpine" --set-string htpasswdImage.pullPolicy="Always" \
  --set-string ExtraContainer.image.registry="docker.io" --set-string ExtraContainer.image.repository="nginxinc/nginx-unprivileged" --set-string ExtraContainer.image.tag="latest" --set-string ExtraContainer.image.pullPolicy="Always" \
  --set containerPorts.http=31311 --set containerPorts.proxy=8080 \
  --set service.ports[0].name=http --set service.ports[0].port=31311 --set-string service.ports[0].targetPort=http --set service.ports[0].protocol=TCP \
  --set service.ports[1].name=proxy --set service.ports[1].port=8080 --set-string service.ports[1].targetPort=proxy --set service.ports[1].protocol=TCP \
  `# --- ingress.servicePort MUST be the port NAME ("proxy"), not the number - see the int64 bug noted in §6 ---` \
  --set-string ingress.servicePort="proxy" \
  --set-string ingress.path="/nats-ui/*" \
  --set-string ingress.pathType="ImplementationSpecific" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="50"
```

Retrieve the basic-auth password (auto-generated and preserved across
upgrades, same `common.secrets.passwords.manage` pattern as
`m8flow-celery-flower`'s — this time with the lookup key correctly
matching a real stored Secret key, learned the hard way from that chart's
own bug, §6):
```bash
kubectl get secret m8flow-nats-ui -n demo -o jsonpath='{.data.NATS_UI_BASIC_AUTH_PASSWORD}' | base64 -d
```

Verified live: `curl https://demo.m8flow.ai/nats-ui/` → `401` with no
credentials, `200` with `-u admin:<password>`.

**Found and fixed the next day (2026-07-31), reported by a real user**:
`431 Request Header Fields Too Large` in the browser, only after logging
into the main app first — never reproducible with a bare `curl` (sends no
cookies). Looked exactly like a textbook "nginx's header buffers are too
small for a real Cookie header" case, and raising this sidecar's own
`client_header_buffer_size`/`large_client_header_buffers` (tried up to
`64k`/8 buffers) had **zero effect** on the failure threshold (~4KB
either way) — because nginx was never the one rejecting the request.
Proved this by hitting nats-nui directly on its own port (`31311`),
bypassing this nginx sidecar entirely, and getting the identical 431 at
the identical threshold — the limit is in **nats-nui's own embedded HTTP
server**, not anything this chart configures. Real fix: nats-nui has no
legitimate use for the browser's Keycloak SSO session cookies anyway
(its own auth is this sidecar's basic-auth layer, not cookie-based) — add
`proxy_set_header Cookie "";` before the `proxy_pass`, so nats-nui never
sees the oversized header at all. Kept a modest client-facing buffer
bump (`client_header_buffer_size 8k`, `large_client_header_buffers 4
16k`) for headroom, well above any realistic session-cookie size. Verified
end-to-end through the real ALB path with cookies up to 10KB — all `200
OK`. **General lesson**: when a fix that should obviously work has zero
effect, check whether the layer you're tuning is actually the one
generating the error — `curl`/`wget` straight to the upstream port,
bypassing your own proxy, settles it in one request.

**A second, separate bug found the same way (2026-07-31)**: even with the
431 fixed and NATS credentials confirmed correct — independently proved
by sending a raw NATS protocol `CONNECT`/`PING` straight to
`m8flow-nats:4222` from a pod and getting back `PONG` — the connection
still showed a stuck warning icon in the UI. Browser console showed
repeated `WebSocket connection to wss://.../nats-ui/api/sub/... failed`.
nats-nui streams live subscription/message data over a WebSocket, not
just plain HTTP, and this nginx sidecar never had the `Upgrade`/
`Connection` header handling needed to proxy that upgrade handshake —
nginx was silently treating it as an ordinary HTTP request, which no
upstream can complete as a WebSocket. Fixed with the standard nginx
WebSocket reverse-proxy pattern: a `map $http_upgrade $connection_upgrade`
block plus `proxy_http_version 1.1`, `proxy_set_header Upgrade
$http_upgrade`, `proxy_set_header Connection $connection_upgrade`, and a
long `proxy_read_timeout` (subscription streams are long-lived and idle
by nature — the default 60s would silently kill them). Verified the
upgrade handshake now reaches the upstream cleanly (a made-up test path
got a normal 404 from the app itself, not a connection-level rejection
from nginx).

Then wire the real URL into the frontend so the NATS tab actually appears
(§5's `frontend` section, `adminUiLinks.natsUiUrl`):
```bash
helm upgrade --install m8flow-frontend charts/m8flow-frontend -n demo --reuse-values \
  --set adminUiLinks.natsUiUrl="https://$DOMAIN/nats-ui/"
```

`persistence.existingClaim` binds to the dedicated, statically-provisioned
`nats_ui_data` EFS volume (§8 — requires `k8s/efs-shared-volumes.yaml`
applied first), mounted at `/db`, matching the ECS reference — so
connections added through the UI now survive a pod restart. This also
sidesteps the same `volumeClaimTemplates`-on-a-Deployment bug as
`m8flow-nats`/`m8flow-connector-proxy`/etc (§6), which had the identical
broken guard. `persistence.enabled=false` (`emptyDir`) still works if
losing saved connections on restart is acceptable.

Still reachable in-cluster without going through the ALB/auth at all, same
as before (useful for debugging, or if you'd rather not expose it):
```bash
kubectl port-forward -n demo svc/m8flow-nats-ui 31311:31311
# then browse http://localhost:31311/ - no basic auth on this path, it
# bypasses the nginx sidecar entirely (goes straight to nats-nui's own port)
```

To actually see anything useful, add a connection in its UI pointing at
`nats://m8flow-nats:4222` (in-cluster DNS — this only works from inside a
`port-forward` tunnel to a pod that can resolve cluster DNS, which
`kubectl port-forward` provides) using the `nats_admin_username`/
`nats_admin_password` credentials from either `m8flow-nats`'s own Secret or
the Secrets Manager backup (§4).

Three real bugs found and fixed while wiring this up (2026-07-30):
- **nginx-unprivileged's default PID path is not writable** —
  `open() "/run/nginx.pid" failed (13: Permission denied)`, crash-looping
  the sidecar container immediately. Same fix as `m8flow-backend`'s/
  `m8flow-celery-flower`'s own nginx sidecars already use: `pid
  /tmp/nginx.pid;` at the top of `nginx.conf`, plus an `emptyDir` mounted
  at `/var/cache/nginx`.
- **`nats-nui`'s own router 404s on the `/nats-ui/` prefix** — it expects
  to be served at `/`, knows nothing about the ingress path used to reach
  it. Fixed with an nginx `location /nats-ui/ { proxy_pass
  http://127.0.0.1:31311/; ... }` — the trailing slash on both sides is
  what makes nginx strip the matched prefix instead of forwarding it
  through unchanged (same class of fix as backend's/celery-flower's own
  SCRIPT_NAME handling).
- **A genuine bug in the vendored `common` library chart**:
  `common.ingress.backend`'s port-type check (`{{- if typeIs "string"
  .servicePort }}...{{- else if or (typeIs "int" .servicePort) (typeIs
  "float64" .servicePort) }}...`) doesn't match the Go type Helm's own
  `--set X=8080` CLI flag actually produces (`int64`, not `int`) — the
  rendered Ingress backend port comes out **empty**, no error at
  `helm template`/`helm upgrade` time, only a K8s API rejection
  (`port name or number is required`). Confirmed by rendering the
  isolated template with `--show-only templates/ingress.yaml`. Workaround
  (not a chart-side fix — this lives in the shared `common` chart, out of
  this repo's control): pass `ingress.servicePort` as the **port name**
  (a string, e.g. `"proxy"`) rather than the raw port number whenever
  setting it via `--set`/`--set-string` on the CLI — the chart's own
  values.yaml file default (an unquoted YAML int) is unaffected, this only
  bites when overriding it from the command line.

---

## 6. Known chart bugs — already fixed, know these before you're surprised by a diff

All fixed on `changes-sethu`, all found by actually deploying (not code
review). If you're reading old history and wondering why some `--set` flag
above looks unnecessary, it's explained here.

| Chart | Bug | Fix |
|---|---|---|
| `m8flow-redis`, `m8flow-minio` | StatefulSet template set `.spec.strategy` (a Deployment-only field) instead of `.spec.updateStrategy` | Renamed the field |
| `m8flow-redis`, `m8flow-minio` | Default `updateStrategy` value was Deployment-shaped (`maxSurge`/`maxUnavailable`) — invalid for a StatefulSet, whose `rollingUpdate` only accepts `partition` | Simplified default to `{type: RollingUpdate}` |
| `m8flow-nats`, `m8flow-nats-ui`, `m8flow-connector-proxy`, `m8flow-nats-consumer`, `m8flow-backend` | Deployment template rendered `.spec.volumeClaimTemplates` (a StatefulSet-only field, invalid on a Deployment) whenever `persistence.enabled=true` — worked around at first via `persistence.enabled=false` (`emptyDir`, no real persistence). Root cause found later: the outer guard was `{{- if .Values.persistence.enabled }}` alone, missing the `(not .Values.persistence.existingClaim)` check the *inner* content already had — so the key rendered (empty but still present, which Kubernetes still rejects on a Deployment) even when `existingClaim` was set specifically to avoid it. `m8flow-nats-ui` had the identical bug, found by grepping for the same broken pattern once `m8flow-nats`'s `helm upgrade` failed with `.spec.volumeClaimTemplates: field not declared in schema`. | Properly fixed: outer guard changed to the same `{{- if and .Values.persistence.enabled (not .Values.persistence.existingClaim) }}` the inner content used, so setting `persistence.existingClaim` now correctly skips `volumeClaimTemplates:` entirely instead of rendering it empty. All five charts now use real static EFS-backed PVCs via `existingClaim` — see §8. |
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
| `m8flow-backend`, `-nats-consumer`, `-celery-worker`, `-celery-flower`, `-notification-worker` | These five charts' `image.tag` defaults had drifted to five *different* values (`1.0.1-rc` through `1.0.6-rc`) over the course of authoring them at different times. All five share one database and one Alembic migration chain. Whichever one happens to run migrations most recently determines the DB's actual schema version — so the moment `m8flow-backend` restarted after `m8flow-notification-worker` (on the newer `1.0.6-rc`) had already advanced the migration history, backend's own (older `1.0.3-rc`) migration scripts couldn't find the revision the DB was now at, and it crash-looped on `Can't locate revision identified by '<rev>'`. Confirmed by comparing `migrations/versions/` directory contents between the two image tags directly (`kubectl run ... --image=...:1.0.3-rc` vs `:1.0.6-rc`, `ls migrations/versions`) — `1.0.6-rc` had 6 extra migration files `1.0.3-rc` didn't. | Standardized all five charts' `image.tag` default on `1.0.6-rc` (the newest, with the full migration chain and the file `notification_worker.py` needs). **Lesson for future image bumps:** these five charts' `image.tag` must always move together — never bump one without the others when they share a database. |
| `m8flow-iam` | `hostnameStrict: false` (the chart's old default) tells Keycloak to dynamically resolve its own advertised hostname *and port* from each incoming request instead of trusting a fixed `KC_HOSTNAME`. The ALB doesn't send an `X-Forwarded-Port` header, so Keycloak fell back to advertising its own internal container port (`6842`) in every OIDC issuer/redirect/auth URL it handed back to the browser — `https://demo.m8flow.ai:6842/realms/...`, a port the ALB doesn't listen on and the browser can't reach. Separately, `KC_HOSTNAME` was set to a *bare hostname* (`demo.m8flow.ai`, no scheme), which — combined with the legacy `KC_PROXY: edge` option — put Keycloak into a deprecated "hostname v1" compatibility mode (visible as a `Hostname v1 options [proxy] are still in use` warning in the pod logs); even after fixing `hostnameStrict`, the discovery document (`/realms/m8flow/.well-known/openid-configuration`) still advertised `http://...:6842` until `KC_HOSTNAME` was also changed to a *full URL*. | `hostnameStrict: true` (default), and `templates/configmap.yaml` now builds `KC_HOSTNAME` as `https://<ingress.hostname>` (a full URL, not a bare hostname) — this switches Keycloak to its v2 hostname provider, which always advertises exactly this URL for every context with no per-request inference at all. Verified via `curl http://m8flow-iam:6842/realms/m8flow/.well-known/openid-configuration` from an in-cluster pod, confirming `issuer`/`authorization_endpoint`/etc. all read `https://demo.m8flow.ai/...` with no port. |
| `m8flow-backend`, `m8flow-celery-flower` (both run an nginx sidecar in front of the app) | `templates/proxy-config.yaml`'s nginx config had `proxy_set_header X-Forwarded-Proto $scheme;` — `$scheme` is nginx's own **local** connection scheme, always plain `http` here (ALB-to-pod traffic inside the cluster isn't TLS; only the ALB's client-facing listener is). This unconditionally *overwrote* the ALB's own correct `X-Forwarded-Proto: https` header with `http` before it ever reached the Flask app. Flask/Werkzeug's proxy-aware URL building (`preferredUrlScheme`/ProxyFix) then constructed every absolute URL — including the OAuth `redirect_uri` — as `http://demo.m8flow.ai:443/...`: wrong scheme, plus a stray `:443` (443 isn't the default port for `http`, so Werkzeug included it explicitly once it had the wrong scheme). Confirmed via the nginx sidecar's own access/error logs (`kubectl logs ... -c nginx`) showing the malformed upstream request, cross-referenced against the app container's debug log line `Redirect URL requested of open ID provider is 'http://demo.m8flow.ai:443/...'`. | Changed to `proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;` in both charts — preserves whatever the ALB actually sent instead of clobbering it with the sidecar's own local scheme. |
| `m8flow-iam` | `ingress.path` default was a bare `"/"` (from an earlier, incorrectly-`tpl`'d `httpRelativePath` expression) instead of `"/realms/*"`, and `ingress.extraPaths` (`/admin/*`, `/resources/*`, `/robots.txt`) wasn't wired into the live Ingress object at all — despite both being *correct in the chart file* from an earlier fix pass. The live release never picked either up: every `helm upgrade m8flow-iam --reuse-values` in between reused the release's **previously resolved values snapshot from install time**, not the chart's current file defaults, so a values.yaml fix with no matching explicit `--set` on the next upgrade is silently a no-op. Net effect: the ALB provisioned *zero* rules for any Keycloak path, and every request to `/realms/*` (including the actual login page and the full OIDC discovery/auth/token flow) fell through to the frontend SPA's catch-all `/*` rule instead — returned HTTP 200, looked like a page, but was actually the wrong app entirely, which is what caused the apparent "redirect loop" (the SPA, landing on a URL its router didn't recognize, kept calling `/api/v1.0/login` again). Confirmed by comparing `kubectl get ingress m8flow-iam -o yaml` (showed `path: /`, no `extraPaths`) against `aws elbv2 describe-rules` on the real ALB listener (zero `/realms/*` rule existed at any priority). | No further chart change needed — the file was already correct. Fixed by re-running `helm upgrade` with the paths passed explicitly via `--set ingress.path=... --set-json ingress.extraPaths=...` instead of relying on `--reuse-values` to pick up the file's defaults. **This is the single most important operational lesson from this pass: `--reuse-values` never picks up new chart-file defaults for anything not already an explicit override on the release — always pass every value you intend to change explicitly, every time, or do a full `-f values.yaml` re-apply.** See the new callout in §5 and §9. |
| `m8flow-iam` | `image.repository`/`image.tag` defaulted to a generic `m8flow/keycloak:26.3.3-debian-12-r0` (looks like a leftover Bitnami-chart-derived placeholder) — this image doesn't exist; the real image built for this environment is `m8flow/m8flow-keycloak`. A fresh install using chart defaults alone would fail to pull the image entirely. | Changed defaults to `m8flow/m8flow-keycloak:1.0.6-rc`. |
| `m8flow-iam` | `httpEnabled` defaulted to `false`, but this chart's proxy default is `KC_PROXY: edge` (TLS terminates at the ALB; Keycloak itself only ever receives plain HTTP inside the cluster) — with HTTP disabled and no TLS configured on the pod itself, Keycloak has nothing to bind to and never becomes ready. | Changed default to `true`. |
| `m8flow-backend`, `m8flow-nats-consumer`, `m8flow-notification-worker` | `minio.endpoint` defaulted to `http://minio:9000` (backend, nats-consumer) or `""` (notification-worker) — the actual MinIO chart in this repo installs as release/service name `m8flow-minio`, not `minio`. Similarly `redis.host` defaulted to `""` on nats-consumer/notification-worker (backend's own default was also `""`). None of these fail loudly — MinIO/Redis calls just silently never reach anything, since name resolution for a nonexistent or empty hostname fails per-request, not at startup. | Defaulted `minio.endpoint` to `http://m8flow-minio:9000` and `redis.host` to `m8flow-redis` everywhere — these are predictable, non-secret values given this repo's own standard chart/release naming, no reason to require them as manual overrides. |
| `m8flow-frontend` | `backendBaseUrl` defaulted to the **old QA environment's absolute URL** (`https://qa.m8flow.ai/api/v1.0`) — a fresh install of this chart on any other domain would have the frontend silently call QA's backend instead of its own. (This does not touch or modify the `qa.m8flow.ai` DNS record itself, which remains untouched and in active use by the old ECS deployment — see §2/§12 — it was purely a stale hardcoded default value inside this chart.) | Changed to a relative path, `/api/v1.0` — correct for any domain, since frontend and backend are always served from the same origin via the shared ALB's path-based routing. |
| `m8flow-nats-consumer` | `nats.subject`, `nats.streamName`, `nats.dedupTTL` all defaulted to `""` even though this deployment only ever uses one correct value for each (`m8flow.events.>`, `m8flow-events`, `86400`) — not secrets, not environment-specific, just never filled in. | Set as real defaults. |
| `m8flow-backend` + `-nats-consumer`/`-celery-worker`/`-celery-flower`/`-notification-worker`/`-iam`/`-mcp-server-service` | The single biggest root cause of the login bug (see §2): `keycloak.url`/`hostname`, `backend.openIdServerUrl`/`openIdClientId`/`databaseUri`/`encryptionKey`, `spiffworkflow.backendUrl`/`authConfigs.*`, `publicBaseUrl`, `flask.sessionSecretKey`, `nats.url`, and the equivalent fields on every sibling chart all defaulted to empty strings with **no install-time enforcement**. A `helm install` with any of these left unset succeeds, deploys, and looks healthy (pods `Running`, readiness probes green) — it only fails later, at first real use, with an opaque runtime error nothing in the deploy output warned about. | Added Helm `required(...)` guards on every one of these fields, in `templates/configmap.yaml`/`secrets.yaml` across all affected charts. `helm install`/`upgrade` now fails immediately with a specific, actionable message (e.g. `execution error at (m8flow-backend/templates/secrets.yaml:14:31): backend.databaseUri is required (postgresql://user:pass@host:5432/dbname)`) instead of deploying broken. See §4a for the full list of what's now required, by chart. |
| `m8flow-backend` + `-nats-consumer`/`-celery-worker`/`-celery-flower`/`-notification-worker` | `keycloak.adminUser`/`keycloak.adminPassword` (`m8flowIam.adminUser`/`adminPassword` on celery-worker/celery-flower) all defaulted to `""` and were never set on any of these five releases. These aren't the backend's own OIDC client credentials (`backend.openIdClientSecretKey`, already required) — they're Keycloak's **master-realm bootstrap admin** (`Admin`/auto-generated password on `m8flow-iam`), used by `keycloak_service.py`'s `get_master_admin_token()` for realm/tenant-provisioning calls against Keycloak's Admin API. Deploys and passes every health check with these empty; only fails the first time any user's login flow actually triggers realm/tenant creation, with `ValueError: KEYCLOAK_ADMIN_PASSWORD or M8FLOW_KEYCLOAK_ADMIN_PASSWORD must be set for realm creation.` | All five charts' `templates/secrets.yaml` now auto-detect this via Helm's `lookup` function against `m8flow-iam`'s own live Secret — no manual copying needed as long as `m8flow-iam` is installed first (see §4a). Falls back to a `required(...)` error (not a silent empty value) if it can't be resolved either way. |
| `m8flow_tenant` seed data (not a chart bug — a data-alignment gap between Keycloak's realm-import and the seeded DB row) | The realm-import file baked into the `m8flow-keycloak` image creates a Keycloak **Organization** named `m8flow` with a **Keycloak-generated random UUID** as its `id` (different every fresh install). The app's login flow reads that UUID out of the JWT (`tenant_id_from_payload` in `tenant_identity_helpers.py`) and looks up a matching `m8flow_tenant` row by `id` OR `slug`. The DB migration that seeds the tenant (`d2b8f0d1a4c5_seed_m8flow_tenant.py`) gives it `id='m8flow'` (a fixed, human-readable string) — which never matches Keycloak's actual UUID on any install. First login after Keycloak issues a real token for a real user (not the bootstrap admin/master-realm path, which is tenant-exempt) fails with `401 invalid_tenant`. Confirmed by comparing `SELECT id FROM m8flow_tenant` against `kcadm.sh get organizations -r m8flow` from inside the `m8flow-iam` pod — the two never matched. | Not fixable in the chart's own config (the realm-import file is baked into the Docker image, out of this repo's reach — see §7), but now fully automated at the orchestration layer: `m8flow-backend` runs a `post-install,post-upgrade` Helm hook Job (`templates/tenant-sync-job.yaml`) that polls for both Keycloak's real organization id and the seeded tenant row, and reconciles them — idempotent, safe to run on every install/upgrade, no manual step. Full details and how to verify it in §4b. |
| `m8flow-iam` | `resources: {}` (empty) with `resourcesPreset: "small"` — the actual CPU/memory limits were entirely implicit, resolved by a lookup table in the shared `common` library chart whose own source comment says "these presets are for basic testing and not meant to be used in production." Every other chart in this repo already had an explicit `resources:` block overriding the preset; only Keycloak was silently relying on it. | Made explicit — set to the exact values the preset was already resolving to (750m/768Mi limits, 500m/512Mi requests), a pure clarity fix verified to produce a byte-identical rendered pod spec (didn't even trigger a restart). The values themselves are still worth revisiting separately — 512Mi/768Mi is on the low side for a JVM workload like Keycloak specifically. |
| `m8flow-celery-worker`, `m8flow-connector-proxy`, `m8flow-mcp-server-service`, `m8flow-minio`, `m8flow-nats`, `m8flow-nats-consumer`, `m8flow-notification-worker`, `m8flow-redis` (8 charts) | `templates/ingress.yaml` guarded the `pathType:` field with `{{- if eq "true" (include "common.ingress.supportsPathType" .) }}` — calling a helper that, like `common.ingress.supportsIngressClassname` before it, was never actually defined anywhere in the published `common` library chart. Invisible until now because none of these 8 charts had `ingress.enabled: true` by default — the broken `include` was never evaluated. Surfaced only when `m8flow-mcp-server-service`'s ingress was enabled for the first time (see below), immediately erroring with `template: no template "common.ingress.supportsPathType" associated with template "gotpl"`. | Same fix as the `supportsIngressClassname` bug: removed the broken conditional wrapper, made `pathType:` unconditional (matching `m8flow-backend`'s/`m8flow-iam`'s/`m8flow-frontend`'s already-working `ingress.yaml`, which never had this guard) — this cluster has no old-Kubernetes-version fallback case that ever needed it. |
| `m8flow-celery-flower` | nginx sidecar's `SCRIPT_NAME` was hardcoded to `/docapi` — copy-paste residue unrelated to Flower, never caught because this component was never actually reachable from outside the cluster before. Flask-family apps (Flower included) use `SCRIPT_NAME` to build self-referential URLs (redirects, static asset links); the wrong value doesn't break the bare landing page but breaks navigation the moment you follow a link inside the app. | Changed to `/flower`, matching Flower's own `--url_prefix` / `celery.flower.urlPrefix`. |
| `m8flow-celery-flower` | `M8FLOW_BACKEND_CELERY_FLOWER_URL_PREFIX` was wired into this chart's ConfigMap and passed to the container, but never actually consumed by anything — `m8flow-backend/bin/run_m8flow_celery_worker.sh`'s `flower_args` construction never adds a `--url_prefix` flag despite this env var existing, and Flower itself doesn't recognize that variable name (its own convention is `FLOWER_*`). Net effect: Flower served at its own root regardless of what path nginx proxied from, so every route under `/flower/*` 404'd except the bare prefix. Only surfaced once this chart's ingress was actually wired to the real ALB for the first time. | Added `FLOWER_URL_PREFIX` (Flower's own native env var, read directly by its Tornado app, independent of the wrapper script) set to the same value as the existing `celery.flower.urlPrefix`. A complete, working chart-level fix — not a stopgap pending an app-side change, though the wrapper script *could* also be fixed to make `M8FLOW_BACKEND_CELERY_FLOWER_URL_PREFIX` do something (out of reach here either way). |
| `m8flow-celery-flower` | `celery.flower.basicAuth` (Flower's HTTP basic-auth credential — Flower has zero auth by default, exposing task/worker internals) lived in `templates/configmap.yaml`, a plaintext, non-encrypted-at-rest object, unlike every other real credential in this repo (which live in `templates/secrets.yaml`, benefiting from this cluster's KMS envelope encryption on Secrets). Not exploitable while this chart had no external ingress, but became a real gap the moment it did. | Moved to `templates/secrets.yaml`, and switched from a plain required value to auto-generated-and-preserved via `common.secrets.passwords.manage` (`skipQuote: true`, `failOnNew: false` — the same "adding a new key to an already-existing Secret" gotcha as m8flow-iam's super-admin password fix required) — no manual credential to lose track of. |
| `m8flow-backend` | `process-models`/`templates` volume mounts (`templates/deployment.yaml`) were attached to the **nginx sidecar container**, not the actual `m8flow-backend` app container — nginx never reads or writes these files at all. Invisible the entire time persistence was disabled everywhere (an unmounted path just meant the app wrote to its own ephemeral local filesystem, which "worked" until anything actually needed the files to be shared/durable); only surfaced when verifying `process_models` were genuinely visible across `m8flow-backend`/`-celery-worker`/`-nats-consumer` for real, for the first time, in this pass. | Moved both `volumeMounts` entries to the actual app container's spec. |
| `m8flow-backend`, `m8flow-celery-worker` | Both used a `subPath` (`process_models`/`templates`) on their `process-models`/`templates` volume mounts; `m8flow-nats-consumer`'s equivalent mount doesn't. Since all three are meant to share the *same* files against the *same* PVC, this inconsistency meant backend/celery-worker's writes would land one directory level deeper (`<pvc-root>/process_models/process_models/...`) than what nats-consumer reads (`<pvc-root>/process_models/...`) — they'd never actually see each other's files despite pointing at the identical PVC. Confirmed and fixed via a real write-from-one/read-from-others test, not just template review. | Removed `subPath` from both — each of the new shared PVCs' own root is already exactly the intended directory (see §8), so no `subPath` nesting is needed or correct here. |
| `m8flow-connector-proxy` | `smtp-attachments` volume mount was hardcoded to `/app/data/email_attachments` with `subPath: email_attachments` — didn't match `smtp.AttachmentsUserAccessDir` (the app's own configured expectation, `/email_attachments`) at all, and `persistence.existingClaim` defaulted empty, meaning the chart's Deployment template fell through to a `volumeClaimTemplates` block — a StatefulSet-only field silently ignored on a Deployment (same known bug class as `m8flow-nats`/`-nats-consumer`/`-backend` before their earlier fixes). Two independent bugs stacked on top of each other, both invisible while `persistence.enabled` effectively never resulted in real storage regardless of its value. | Fixed the mount path to `/email_attachments` (no `subPath` — same reasoning as above), and set `persistence.existingClaim` to bypass the broken `volumeClaimTemplates` branch entirely, matching the established fix pattern. |
| `m8flow-backend`, `m8flow-celery-worker`, `m8flow-nats-consumer` | The most severe bug of this whole EFS pass, and the one that slipped past an earlier "verified working" check: after removing `subPath` (row above), the `process-models`/`templates` volume mounts landed at `/app/data/process_models`/`/app/data/templates` (backend, celery-worker) — but the *app's own* configured read/write path (`backend.bpmnSpecAbsoluteDir`, `templates.storageDir`) was `/app/process_models`/`/app/templates`, a completely different directory one level up. The earlier write-then-read test (§8) wrote directly into the *mount point* and confirmed the three pods could see each other's files there — which proved the **mount** worked, but never proved the **app** actually used that mount, since the app was configured to read/write somewhere else on the same container's local filesystem instead. `m8flow-nats-consumer` had a related but different mismatch (`templates.storageDir` defaulted to `/data/templates`, not matching its own `/app/templates` mount either). Caught only because the user cross-referenced the live QA ECS task definitions' actual container mount paths against these charts, not from any runtime error — a wrong-but-mounted path silently just means the app reads/writes its own ephemeral local directory, which "works" with no error of any kind. | Changed `m8flow-backend`'s and `m8flow-nats-consumer`'s `templates/deployment.yaml` volume mounts, and `m8flow-celery-worker`'s `extraVolumeMounts` in `values.yaml`, to `/app/process_models`/`/app/templates` — matching each app's own configured path exactly, not just matching each other. Re-verified with a fresh write-from-one/read-from-others test at the corrected paths (the original test's *shared-mount* result still held; only the *app-uses-the-mount* half needed re-proving). **Lesson: a shared-volume test must write through the app's actual configured path, not just any arbitrary point under the mount — otherwise it only proves the mount, not the wiring.** |
| `m8flow-notification-worker` | `backend.bpmnSpecAbsoluteDir` defaulted to `/app/process_models`, but this chart's own `process-models` volume is mounted at `/data/process_models` (matching the ECS reference) — same mismatch class as the row above, not caught earlier because this chart's persistence was still off (`emptyDir`) at that point. | Changed default to `/data/process_models`, matching the chart's own mount path. |
| `m8flow-backend` | "Platform admin sign in" (a separate login path targeting Keycloak's **master** realm, distinct from the normal `m8flow`-realm user login) failed with Keycloak's `Invalid parameter: redirect_uri`. Root cause: `spiffworkflow.authConfigs.one.clientId` defaulted to `"admin-cli"` — Keycloak's built-in CLI client, which has no `redirectUris` configured for any app domain (it's meant for direct token grants, not browser redirects). The client that actually should be used (`m8flow-backend`, correctly configured in master with this domain's redirect URI) is normally created by `m8flow-backend/bin/ensure_keycloak_master_super_admin.sh` — but that script is wired up **only** in the app repo's local `docker-compose.yml`, never invoked anywhere in this Kubernetes deployment, so that client never existed here at all. | Changed the default to `"m8flow-backend"`, added an auto-generated client secret (`common.secrets.passwords.manage`, same pattern as celery-flower's basic-auth password), and added a new `post-install,post-upgrade` Helm hook Job (`templates/master-admin-client-sync-job.yaml`, `masterAdminClientSync.enabled`) that creates/updates that client in the master realm via Keycloak's Admin REST API — mirrors the docker-compose script's client-provisioning logic (reimplemented via `curl`/`jq` since the Job container has no `kcadm.sh`), same category of fix as the existing tenant-sync Job. Verified live: the client now exists with the correct `redirectUris`, and the auth endpoint returns the real login form instead of the error page. |
| `m8flow-backend` | Logging in via "Platform admin sign in" (once the row above was fixed) then failed every API call with `NotAuthorizedError` — login succeeded, but authorization is a separate check the app makes against a `super-admin` realm role it expects in the JWT's `roles` claim. That role didn't exist, the newly-created master-realm client had no protocol mapper putting realm roles into the token at all, and the `super-admin` user (already created independently by `m8flow-iam`'s own baked-in Keycloak entrypoint, with Keycloak's own `admin`/`create-realm` roles) was never granted this separate, app-specific role. | Extended `master-admin-client-sync-job.yaml` to also: create the `super-admin` realm role if missing, add a `roles` protocol mapper (`oidc-usermodel-realm-role-mapper`) to the client so realm roles actually appear in the token, and assign the role to the super-admin user — all idempotent, mirroring the equivalent steps in the same docker-compose-only script. Added `keycloak.superAdminUser` (auto-detected from `m8flow-iam`'s Secret, same pattern as `adminUser`/`adminPassword`) so the Job knows which username to grant the role to. Verified by decoding a real access token — its `roles` claim now includes `super-admin`. |
| `m8flow-backend`, `-nats-consumer`, `-connector-proxy`, `-nats`, `-nats-ui`, `-notification-worker` (6 charts) | `persistence.existingClaim` (which real PVC to bind to, §8) was never a chart *default* — only ever supplied via an explicit `--set` flag in §5's install commands. Forgetting it wasn't consistently loud: on these 6 charts (all Deployments), `persistence.enabled` defaulting to `true` with `existingClaim` empty rendered a `volumeClaimTemplates:` block — a StatefulSet-only field, always invalid on a Deployment regardless of content — so `helm install` *did* fail, but with a generic, unhelpful Kubernetes API schema error (`unknown field "volumeClaimTemplates"`) that gives no hint what to actually fix. A silent, no-error case existed too: any chart install that runs *before* someone remembers to add the flag just deploys successfully with ephemeral storage. | Added an explicit Helm `fail(...)` guard in each chart's `templates/deployment.yaml`, in the same place `existingClaim` is consumed: if `persistence.enabled=true` and `existingClaim` is empty, `helm install`/`upgrade` now fails immediately with a specific, actionable message (e.g. `processModels.persistence.existingClaim is required when processModels.persistence.enabled=true (e.g. m8flow-demo-process-models) - ... See docs/operations-guide.md §8.`) instead of either a cryptic schema error or a silent ephemeral-storage fallback. The now-permanently-unreachable `volumeClaimTemplates:` blocks (dead code on a Deployment either way) were removed entirely rather than left in place. |
| `m8flow-celery-worker` | Initially left out of the row above as a "deliberate exception" — this chart had no dedicated `processModels`/`templates.persistence` fields, only the generic `extraVolumes`/`extraVolumeMounts` escape hatch, with the real PVC names (`m8flow-demo-process-models`/`m8flow-demo-templates`) hardcoded directly as *chart defaults* inside those generic arrays. That's inconsistent with every other chart in this repo (environment-specific values are either `required(...)`-guarded or explicitly `--set` at install, never baked into a "generic" default) and gave this one chart no fail-fast protection at all if someone ever cleared or overrode those arrays. | Added real `processModels`/`templates.persistence` fields (same shape as `m8flow-backend`), wired natively into `templates/deployment.yaml` with the same `fail(...)` guard as the 6 charts above; `extraVolumes`/`extraVolumeMounts` reverted to genuinely generic, empty-by-default escape hatches. Verified the change is a pure chart-authoring improvement with zero live impact — the new dedicated-field rendering produces byte-identical output to the old hardcoded-array one, so the live pod didn't even need to restart. |
| `m8flow-backend`, `-nats-consumer`, `-notification-worker` | Two more fields in the same unguarded-empty-string family as §2's login bugs, this time only surfacing once someone actually *started a process* rather than just logging in: `backend.connectorProxyUrl` and `backend.celeryBrokerUrl`/`celeryResultBackend` all defaulted to `""` on all three "backend-family" charts, never `required(...)`-guarded, never set in any §5 install command. Empty `celeryBrokerUrl`/`celeryResultBackend` makes the Celery client library fall back to *its own* default (`redis://localhost:6379`) — nothing listens on `localhost` in this cluster, so starting a process failed with `OperationalError: Error 111 connecting to localhost:6379. Connection refused.`, which also left the process instance permanently stuck in `Error` status (so every subsequent task submission against it then failed too, a second, downstream-only symptom of the same root cause). Empty `connectorProxyUrl` is worse to spot because it fails *silently*: `ServiceTaskService.available_connectors()` swallows the connection failure and the endpoint still returns `200 {}` with an empty list, so the UI shows "No connectors are available" rather than any kind of error — indistinguishable from a deployment that genuinely has zero connectors configured. | Defaulted `celeryBrokerUrl`/`celeryResultBackend` to `redis://m8flow-redis:6379/0` (the same value `m8flow-celery-worker`/`m8flow-celery-flower` already used correctly) and `connectorProxyUrl` to `http://m8flow-connector-proxy:8004` on all three charts. Verified live: `m8flow-connector-proxy`'s `/v1/commands` endpoint (what `available_connectors()` actually calls) is now reachable from `m8flow-backend` and returns a real, non-empty connector list. |
| `m8flow-celery-worker` | `connectorProxyUrl` default was `http://m8flow-connector-proxy:6844` — a stale/wrong port. `m8flow-connector-proxy`'s real Service port is `8004` (confirmed both from its own chart's `port:` field and a live in-cluster connection test — `8004` responds, `6844` times out completely, nothing listens there). | Corrected to `8004`. |
| `m8flow-nats-consumer`, `m8flow-notification-worker` | Applying the fix above via `helm upgrade` updated both charts' ConfigMaps correctly, but neither pod restarted — unlike `m8flow-celery-flower`'s `templates/deployment.yaml` (which has a `checksum/configuration` pod annotation specifically to force a rollout whenever the ConfigMap's rendered content changes), these two charts' Deployment templates have no such annotation, so a config-only change (no image/resource/etc. change) is invisible to the rollout controller and the already-running pod keeps its stale env vars indefinitely. Not unique to this fix — applies to *any* future config-only change to either chart. | Worked around this time with a manual `kubectl rollout restart`. Not yet fixed at the chart level (would mean adding the same `checksum/configuration` annotation pattern celery-flower already uses) — flagging as a real gap, not fixing preemptively across every chart without being asked. |
| `m8flow-backend` | Template Gallery showed "No templates are available at this time" on every fresh install. Not a data/content issue as first assumed — the app ships 7 real, bundled sample template ZIPs (`m8flow-backend/sample_templates/*.zip`) and has a dedicated startup step (`load_sample_templates()`, gated by `M8FLOW_LOAD_SAMPLE_TEMPLATES`, defaults to `true` in the app's own `sample.env`) that loads them into the DB on every boot — this chart never wired that env var at all, not even as an empty/off default; it simply didn't exist anywhere in the chart. | Added `templates.loadSampleTemplates` (defaults `true`, matching the app's own `sample.env`), wired through both `configmap.yaml` (`M8FLOW_LOAD_SAMPLE_TEMPLATES`) and `deployment.yaml`'s `env:` list — adding the ConfigMap key alone wasn't sufficient on its own first attempt, a config value only reaches the container if something in the Deployment's `env:` actually references it via `configMapKeyRef`, a distinct step from just adding the key to the ConfigMap's `data:` block. Verified live by querying the `m8flow_templates` table directly — all 7 bundled samples are now present (`created_by = 'system'`), alongside the 2 templates already created manually during testing. |
| `m8flow-nats-consumer`, `m8flow-notification-worker` | A repo-wide audit (triggered by finding 3 unguarded-empty fields in one day) found `keycloak.url`/`keycloak.hostname`, `backend.urlForFrontend`, and `openId.clientId`/`openId.serverUrl`/`openId.clientSecretKey` were **all** unguarded and defaulting to `""` on both charts — despite the exact same fields being `required(...)`-guarded on `m8flow-backend` since the earlier login-bug-chain fix pass. An earlier heuristic pass (grepping for `.Values.X` near the word "required" anywhere in the file) had wrongly counted these as already covered — they were referenced, just never actually wrapped in `required(...)`. Confirmed live and actively broken: both pods' logs showed repeated `ConnectionRefusedError`/`MaxRetryError` against `http://localhost:6842` (Keycloak's `config.py::keycloak_url()` falls back to this literal default when `KEYCLOAK_URL`/`M8FLOW_KEYCLOAK_URL` are both empty) every time `shared_realm_bootstrap` tried to reconcile the tenant/organization at startup — meaning this reconciliation had likely never once succeeded on either component. | Added the same `required(...)` guards `m8flow-backend` already has, with the same message style, to both charts' `configmap.yaml`/`secrets.yaml`. Applied live with the same values already used for `m8flow-backend` (same Keycloak client, same domain). Verified: the `Connection refused` errors are gone from both pods' logs after restart. |
| `m8flow-nats-consumer`, `m8flow-notification-worker` | Same audit, lower severity: `backend.encryptionLib` and `spiffworkflow.wsgiPathPrefix` both defaulted to `""` on these two charts while `m8flow-backend`/`m8flow-celery-worker` correctly default to `cryptography`/`/api`. Not confirmed to cause an active failure the way the row above did, but a real inconsistency across charts that are supposed to share byte-identical encryption behavior (they decrypt data encrypted by each other) worth closing rather than leaving as a latent risk. | Defaulted both to match `m8flow-backend`'s values (`cryptography`, `/api`) on both charts. **Applying the `wsgiPathPrefix` fix live via `--set-string spiffworkflow.wsgiPathPrefix=/api` without `MSYS_NO_PATHCONV=1` on Windows Git Bash silently mangled the value into `C:/Program Files/Git/api`**, crash-looping both pods with `SPIFFWORKFLOW_BACKEND_WSGI_PATH_PREFIX must start with '/'` — caught immediately via a post-upgrade stability check (pods looked `Running` for ~25s before actually crash-looping), not assumed from a clean `helm upgrade` exit code. Re-applied correctly with `MSYS_NO_PATHCONV=1`; verified both pods stable with clean logs afterward. **A reminder of why "helm upgrade succeeded" and "pod shows Running" are both insufficient proof of a fix — wait past the first restart cycle and check logs.** |
| Every install command in §5 using `ingress.annotations."alb.../listen-ports"` (backend, mcp-server-service, frontend, celery-flower, n8n) | The documented value `'[{"HTTP":80},{"HTTPS":443}]'` — copied verbatim into every install command in this doc — actually fails when run: Helm's own `--set`/`--set-string` value parser treats the comma *inside* the value as a top-level key=value separator, even though it's nested inside `[...]`, producing `Error: failed parsing --set-string data: key "{\"HTTPS\":443}]" has no value`. Confirmed live installing `m8flow-n8n` for the first time (2026-07-30) — the command "succeeded" on a retry only because the comma-free single-listener form was tried first, silently leaving the ALB with an HTTP-only listener (no 443) until the mistake was caught by explicitly checking `aws elbv2 describe-listeners` rather than trusting a clean `helm upgrade` exit code. Every other chart's install command in this doc has carried this same latent bug — none of them had been re-run from a clean shell to notice, since `--reuse-values` masked it (once a listener config is live, later upgrades never need to re-pass this flag). | Escaped the comma: `'[{"HTTP":80}\,{"HTTPS":443}]'` — Helm strips the backslash and stores the identical final annotation value (confirmed via `kubectl get ingress ... -o jsonpath='{.metadata.annotations...}'` showing the correct unescaped JSON server-side). Fixed in all 6 occurrences across this doc. **General lesson, same family as the MSYS path-mangling one above**: any `--set`/`--set-string` value containing an unescaped top-level comma needs `\,`, even when the comma looks "protected" inside brackets/quotes to a human reader — Helm's parser doesn't do real JSON-aware bracket matching. |

### Found by an actual clean-room fresh-install test

Everything above was found by auditing/upgrading an *already-running* deployment. None of it proves a brand-new install actually completes. So one was run for real: a new namespace, fresh secrets (not copies of the live ones), two throwaway databases on the same RDS instance, no ingress — every chart in this repo installed in documented order, verified healthy, then fully torn down. It found 3 more real bugs no amount of upgrading the live system could have surfaced:

| Chart | Bug | Fix |
|---|---|---|
| `m8flow-backend` | `spiffworkflow.authConfigs.zero.clientId` is `required(...)` in the chart but was **never mentioned anywhere** in §5's documented install command or §4a's required-fields table. A user following the docs exactly would have `helm install` fail on the very first chart that needs it, with no warning this was coming. Only surfaced because this test used the documented command verbatim instead of the live release's already-complete, already-correct `--reuse-values` history. | Added `--set spiffworkflow.authConfigs.zero.clientId="m8flow-backend"` to §5's install command and a row to §4a's table. |
| `m8flow-backend`'s `tenant-sync-job.yaml` | A **genuinely new, latent bug**, only exposed by combining two things that had never happened together before: a truly fresh install, and this same day's `loadSampleTemplates` fix. Root cause: none of the 44 `m8f_tenant_id` foreign keys in this schema are deferrable, so `shared_realm_bootstrap`'s app-side reconciliation (`m8flow_backend/startup/shared_realm_bootstrap.py`, out of this repo's reach — see AGENTS.md's rules on the `m8flow` repo) updates child rows to reference the new Keycloak organization id *before* the parent `m8flow_tenant.id` row itself is updated to match — always backwards, given non-deferrable constraints, and previously invisible because `m8flow_templates` (the one table this actually hit) was *always empty* on every fresh install until today's `loadSampleTemplates` fix started actually populating it. `celery-worker` crash-looped on this repeatedly (`ForeignKeyViolation: insert or update on table "m8flow_templates" ... is not present in table "m8flow_tenant"`) — not a race that resolves with retries, a deterministic failure on every attempt. The live demo was never at risk retroactively: it reconciled its tenant id years before templates ever existed there, so this ordering bug's one problem table was always empty when *its* reconciliation ran. | This repo's own `templates/tenant-sync-job.yaml` (a `post-install,post-upgrade` Job, not the buggy app-side code path) already used the correct pattern for one table (`DELETE FROM refresh_token WHERE m8f_tenant_id = ...` — sidestep instead of migrate, since refresh tokens are trivially regenerable). Extended the same Job with an identical `DELETE FROM m8flow_templates WHERE m8f_tenant_id = '${CURRENT_ID}' AND created_by = 'system'` before the `UPDATE m8flow_tenant` — safe because `load_sample_templates()` is idempotent and recreates any missing ones on the next backend restart, and scoped to `created_by='system'` specifically so it can never touch anything a real user created. Verified live: `m8flow_tenant.id` correctly reconciled to the real organization id, `celery-worker` stopped crash-looping immediately after. |
| `m8flow-celery-flower` | The basic-auth password was documented (right above, and in the chart's own comment) as "auto-generated and preserved across upgrades," but never actually was. `common.secrets.passwords.manage` preserves a password by `lookup`-ing the *existing* Secret for a key matching the `key` param it's given (`M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH_PASSWORD`) — but `secrets.yaml` only ever wrote the combined `user:password` string under a *different* key name (`M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH`, no `_PASSWORD` suffix). That lookup key never existed in the Secret, so the "preserve" branch never triggered — every single `helm upgrade`, including ones that touch nothing about this chart, minted a brand-new random password. Confirmed live: 10 revisions since Jul 27, the credential a user had bookmarked (`admin:XpmCgleKwyFtTn36`) no longer worked days later, with no one having intentionally rotated it. Found because the user asked "did the celery flower password change?" after noticing their saved credential stopped working, prompted by the `adminUiLinks` investigation below. | Added a second Secret key, `M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH_PASSWORD`, storing just the password (not the combined string) — exactly the key name/shape `passwords.manage`'s lookup expects, so it can actually find and reuse it next time. Verified live with two consecutive upgrades: first one still rotated the password one final time (the correct-named key didn't exist yet to look up), second one left it unchanged (`admin:rYl5Yf3d3sALMACX`, confirmed identical before/after). Current live credential is now stable — retrieve with the command above; anyone with the old bookmarked value needs to re-fetch it once, not on every future upgrade. **General lesson**: any future `passwords.manage` usage in this repo should be double-checked that its `key` param matches an actual field name written into that same Secret — a silent mismatch here was invisible via `helm template`/rendering (no error, just always-empty lookup), and only surfaces as "why did my password change again" days-to-weeks later. |
| `m8flow-celery-flower` | Every backend-family chart auto-detects Keycloak's master-realm bootstrap admin as **two** values (`adminUser` + `adminPassword`) from `m8flow-iam`'s live Secret — except this one, which only ever had an `adminPassword` field. `m8flowIam.adminUser` didn't exist anywhere in the chart, so the admin password-grant call this component makes at every startup always sent an empty username, 401'ing every single time (`requests.exceptions.HTTPError: 401 Client Error: Unauthorized for url: http://m8flow-iam:6842/realms/master/protocol/openid-connect/token`). Confirmed this was **already happening on the live demo too**, not just the fresh-install test — it had just never been looked at closely enough to notice, since Flower's core monitoring function still worked fine regardless. | Added `m8flowIam.adminUser` (auto-detected from `m8flow-iam`'s Secret, identical pattern to every sibling chart), wired through `secrets.yaml` and `deployment.yaml`'s `env:` list. Applied to both the fresh-install test and the live demo; verified the `401` is gone from both. |
| `m8flow-backend` | A line-by-line audit of the app's own `m8flow/sample.env` (the source of truth for every env var the app reads, for local dev) against every chart found 5 real fields missing entirely: `SPIFFWORKFLOW_BACKEND_AUTH_CONFIGS__{0,1}__label` (display labels for the two realm auth configs — cosmetic, but genuinely absent) and `M8FLOW_NATS_UI_URL`/`M8FLOW_MCP_SERVER_URL`/`M8FLOW_CELERY_FLOWER_URL` (browser-reachable links the app embeds in its own super-admin UI so users can find these features without being told the URL out-of-band — real functionality, silently missing since these charts were authored). Both `mcp-server-service` and `celery-flower` have had real external URLs since earlier this same session; nothing surfaced that in-app. | Added all 5 as new chart fields (`spiffworkflow.authConfigs.{zero,one}.label`, new `adminUiLinks.{natsUiUrl,mcpServerUrl,celeryFlowerUrl}` block), wired through `configmap.yaml` and `deployment.yaml`'s `env:` list, set to the real live URLs. `natsUiUrl` deliberately stays empty (§5) — `m8flow-nats-ui` has no external ingress here, and the app's own convention treats an empty value as "hide this section," not "broken link." **Applying this surfaced the sharper `--reuse-values` gotcha documented at the top of §5** — omitting even one sibling of a brand-new nested values block broke the deployment outright (`CreateContainerConfigError`), not just silently. **Corrected below — this row's fix wired the block onto the wrong chart entirely.** |
| `m8flow-backend` (fix was on the wrong chart) | QA reported two live bugs on `demo.m8flow.ai`: the super-admin Celery tab showed the browser error "localhost refused to connect.", and the NATS tab wasn't visible at all. Root cause traced through `m8flow-frontend/src/utils/useConfig.ts` (app repo, read-only): `CELERY_FLOWER_URL`/`NATS_UI_URL`/`MCP_SERVER_URL` are resolved by `getRuntimeOrBuildConfig()`, which reads `window.spiffworkflowFrontendJsenv.<name>` first — a global populated **only** by the frontend container's own entrypoint script (`m8flow_frontend_entrypoint.sh`, app repo), which maps plain env vars (`M8FLOW_CELERY_FLOWER_URL` etc.) from **its own pod's environment** into `index.html` at container startup. The row directly above wired these three values onto `m8flow-backend`'s chart instead — `m8flow-backend`'s Python source never reads any of these three env var names (confirmed: zero matches across the whole backend repo), so that wiring was silently inert from the moment it was added. With no runtime value available, the frontend fell through to its Vite **build-time** fallback (`vite.config.ts`): `natsUiUrl` defaults to `''` (→ tab hidden, `NATS_MONITORING_ENABLED = Boolean(NATS_UI_URL)`), `celeryFlowerUrl` defaults to the hardcoded local-dev value `'http://localhost:6850'` — baked into the Docker image at build time, which is exactly why the browser tried (and failed) to reach `localhost`. QA's colleague's theory that this needed "a separate build" was reasonable given the symptom, but incorrect: the runtime-injection path exists precisely so these URLs never require an image rebuild. | Removed the dead `adminUiLinks` block entirely from `m8flow-backend` (`values.yaml`, `configmap.yaml`, `deployment.yaml`). Re-added the identical block on `m8flow-frontend` instead (same field names, same `configmap.yaml`/`deployment.yaml` `env:` wiring pattern), and moved the `--set adminUiLinks.*` flags from backend's install command to frontend's (§5). Verified via `helm template` that backend's render no longer references any of the three URLs and frontend's render now sets all three as plain container env vars, matching exactly what the entrypoint script expects. Applied live to `demo.m8flow.ai` (`m8flow-backend` rev 36, `m8flow-frontend` rev 8, both rolled out healthy) — confirmed by reading the running frontend pod's actual served `index.html`: `window.spiffworkflowFrontendJsenv.M8FLOW_CELERY_FLOWER_URL = 'https://demo.m8flow.ai/flower/'` is now present (was previously absent, hence the Vite `localhost:6850` build-time fallback). The Celery bug is fully fixed. `M8FLOW_NATS_UI_URL` is correctly still absent from the injected config, by design — `natsUiUrl` stays `""` because `m8flow-nats-ui` still has no real external ingress (see §12); the NATS tab staying hidden is now confirmed to be this deliberate default working as intended, not a wiring bug. Whether to actually expose `m8flow-nats-ui` externally (the chart already supports `ingress.enabled`, just never given a real `hostname`) is a separate decision — NATS UI has no built-in authentication of its own, so doing so would need some access-control layer (ALB-level basic auth/Cognito, IP allowlist, etc.) decided on purpose, not as a side effect of this fix. |

**The rest of the sample.env audit — checked, not acted on, documented here so the finding isn't lost**: `SPIFFWORKFLOW_BACKEND_OPEN_ID_ADDITIONAL_VALID_ISSUERS`, `SPIFFWORKFLOW_BACKEND_AUTH_CONFIGS__1__additional_valid_client_ids`, `KEYCLOAK_ENABLE_CLIENT_AUTH`, `M8FLOW_KEYCLOAK_SPOKE_CLIENT_ID`, `SPIFFWORKFLOW_BACKEND_API_PATH_PREFIX`, `M8FLOW_FRONTEND_BASE_URL`, `M8FLOW_STARTUP_DIAGNOSTICS`, `M8FLOW_EXTERNAL_FORM_LINK_TTL_SECONDS`, and `M8FLOW_NOTIFICATION_SWEEP_{INTERVAL,GRACE}_SECONDS`/`MAX_ATTEMPTS` are all confirmed absent from every chart in this repo too. None were wired, for these reasons:
- `M8FLOW_KEYCLOAK_SPOKE_CLIENT_ID`, `SPIFFWORKFLOW_BACKEND_API_PATH_PREFIX`, `M8FLOW_FRONTEND_BASE_URL`, `M8FLOW_STARTUP_DIAGNOSTICS` — the app's own documented fallback (in `sample.env`'s comments or `config.py`) already matches what this deployment needs (`m8flow-backend`, `/v1.0`, falls back to `publicBaseUrl`, `false` respectively) — confirmed by observed behavior matching those defaults throughout this session, not just assumed.
- `M8FLOW_NOTIFICATION_SWEEP_INTERVAL_SECONDS`/`GRACE_SECONDS`/`MAX_ATTEMPTS` — `notification-worker`'s own logs already show `Sweep loop started (every 60s)`, matching `sample.env`'s suggested default exactly, confirming the app's internal fallback is already in effect. Not wired means not *tunable* without a chart change, not currently broken.
- `M8FLOW_EXTERNAL_FORM_LINK_TTL_SECONDS` — same reasoning, presumed to match the app's own default (7 days); not independently confirmed live the way the sweep interval was.
- `SPIFFWORKFLOW_BACKEND_OPEN_ID_ADDITIONAL_VALID_ISSUERS`, `SPIFFWORKFLOW_BACKEND_AUTH_CONFIGS__1__additional_valid_client_ids`, `KEYCLOAK_ENABLE_CLIENT_AUTH` — genuinely uncertain whether these matter for this deployment's specific "Platform admin sign in" flow (fixed earlier this session via a different mechanism — a dedicated master-realm client, not an additional-issuers/additional-client-ids allowlist on the existing one). Flagging rather than guessing; would need to actually test whether a master-realm-issued token is ever expected to be presented to the regular `m8flow`-realm-scoped API before wiring this — no evidence either way yet.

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
- ~~`m8flow-jira-mcp` has no Helm chart, image, or source in this repo at
  all.~~ **Outdated as of 2026-07-29** — both `m8flow-jira-mcp` and
  `m8flow-n8n` now have charts (§5), authored against the real images
  already running in QA ECS. `m8flow-mcp-server-service` and
  `m8flow-notification-worker` also now have charts (authored and deployed
  earlier this session — see §5).
- **The seeded `m8flow` tenant's `id` never matches Keycloak's actual
  generated Organization ID on a fresh install.** Fully worked around at
  the orchestration layer now — see §4b for the automated Helm hook Job
  and §6 for the full root cause — so this no longer blocks anyone. The
  *real* fix is still on the app side, in one of two places, neither of
  which is reachable from this repo: (a) the realm-import JSON baked into
  the `m8flow-keycloak` image could pin a fixed Organization `id` matching
  the seed migration's `'m8flow'` value (if Keycloak's org-import format
  supports specifying one — needs checking against Keycloak 26's import
  schema), or (b) the seed migration / a bootstrap step could read
  Keycloak's actual generated org ID back via its Admin API and write it
  into the tenant row instead of hardcoding `'m8flow'`. Either fix belongs
  in the `m8flow` app repo, out of scope here — flag it to whoever owns
  that repo. The chart-level workaround here is intentionally permanent,
  not a stopgap to remove once the app fixes this — it costs nothing on an
  already-synced install (single no-op DB read every upgrade).

---

## 8. Storage — EFS and RDS

```bash
kubectl get storageclass
```

### What EFS is, and why this deployment needs it

**EFS (Elastic File System)** is AWS's managed **NFS** (network file
system) service — a directory tree, mounted over the network, that
multiple compute instances (here, multiple pods, possibly on different
EKS nodes) can read and write **at the same time**. That's the one
property that matters most here: an EBS volume (AWS's other, more common
persistent-disk option) can only ever be attached to **one** node at a
time (`ReadWriteOnce`), so it can't back anything two pods need to see
simultaneously. EFS's `ReadWriteMany` support is the only reason
`process_models`/`templates` can be a single shared directory that
`m8flow-backend`, `m8flow-celery-worker`, and `m8flow-nats-consumer` all
read and write concurrently, instead of three separate, silently-diverging
copies.

**Why this deployment needs *any* persistent filesystem at all**: without
one, every chart's data volume falls back to `emptyDir` — storage that
lives only as long as that specific pod does. The moment a pod restarts
(a deploy, a node drain, a crash) it's gone. Fine for genuinely disposable
scratch space; wrong for anything the app expects to survive a restart —
uploaded BPMN process models, notification/email templates, SMTP
attachment files, NATS JetStream message data, MinIO's actual bucket
contents.

**How it's wired in this repo, concretely**: one EFS filesystem
(`fs-04fbdf8906d3bf3e5`, `m8flow-efs`) backs everything, provisioned by
`m8flow-deployment/modules/efs` via Terraform. Kubernetes doesn't mount an
EFS filesystem directly — the **EFS CSI driver**
(`enable_efs_csi_driver` in `modules/eks`, pods running in `kube-system`)
is the translation layer between a Kubernetes `PersistentVolumeClaim` and
an actual mount on the filesystem. Within one EFS filesystem, AWS lets you
carve out **access points** — each one is a fixed root directory plus a
POSIX UID/GID, effectively a scoped, permissioned view into one
subdirectory of the whole filesystem. Every component in this repo that
needs real storage gets its own access point (`data`, `process_models`,
`templates`, `smtp_attachments`, `nats_data`, `nats_ui_data`,
`notification_worker_data` — defined in `m8flow-deployment/envs/shared/
main.tf`'s `local.shared_efs_access_points`), and each access point is
bound to exactly one Kubernetes PVC (see the two StorageClasses below for
how). "Shared" storage (`process_models`/`templates`) isn't a special EFS
feature — it's just the same PVC referenced by more than one chart's
`persistence.existingClaim`.

### Two EFS storage classes, two different jobs

Both provisioned on the *same* underlying EFS filesystem —
`fs-04fbdf8906d3bf3e5` (`m8flow-efs`, provisioned by `modules/efs` in
`m8flow-deployment`) — but for two genuinely different needs:

- **`efs-demo`** — dynamic provisioning (`provisioningMode: efs-ap`).
  Every PVC created against it gets a brand-new, isolated EFS access
  point + subdirectory under `/demo`, auto-created by the CSI driver, with
  a unique POSIX UID/GID (drawn from `gidRangeStart`/`gidRangeEnd`,
  1000–2000). Right for data that's genuinely private to one component —
  **only `m8flow-redis` uses it** now. Defined in
  `m8flow-deployment/k8s/storageclass-efs-demo.yaml`.
- **`efs-demo-static`** — static provisioning, no dynamic-provisioning
  parameters at all. Binds directly to 7 **pre-created, named** EFS access
  points (Terraform-managed — `m8flow-deployment/envs/shared/main.tf`'s
  `local.shared_efs_access_points`, via `modules/efs`), via hand-written
  `PersistentVolume`/`PersistentVolumeClaim` pairs in
  `m8flow-deployment/k8s/efs-shared-volumes.yaml`. Right for data that
  needs a fixed, predictable path — either because it's **shared across
  multiple components** (`process_models`/`templates`), a component needs
  its own **dedicated but still named/stable** path (`data`,
  `smtp_attachments`, `nats_data`, `nats_ui_data`,
  `notification_worker_data`), or just because a named, stable path is
  clearer than an opaque per-PVC UUID. Matches the old ECS deployment's
  EFS mount layout (confirmed against its task definitions), which is what
  prompted this — the original dynamic-per-PVC scheme silently gave every
  component its own **isolated** directory, which is exactly wrong for
  data multiple components are meant to see as one shared thing.

### What uses EFS, and which storage class

**"Mount path" below is where the volume lands inside the container. "EFS-side path" is the root directory that same access point exposes on the filesystem itself — the value you'd see in the AWS Console under EFS → Access points → Path. These are two unrelated strings by design** (an access point rooted at `/demo/nats_ui_data` on EFS can mount at `/db` inside a container simply because that's where the app expects its data directory) — don't expect them to match, and don't read a mismatch as a bug. The one exception: `m8flow-redis`'s access point is **dynamically provisioned** (the `efs-demo` StorageClass, not Terraform), so it has no human-readable name — the CSI driver mints an opaque `/demo/pvc-<uuid>` directory and a matching AWS access point with no `Name` tag the moment the PVC is created. If you're looking at the EFS console and counting access points, expect **10 total** (as of 2026-07-30, after cleaning up 2 orphaned ones — see the full raw ID reference table right after this one): the 9 named ones below + 1 bare `demo` root (Terraform pre-creates this so the dynamic provisioner has a valid parent directory to nest under — it isn't mounted by any pod itself) + Redis's unnamed dynamic one. Every single one is now genuinely bound to something — confirmed via `kubectl get pv` showing `Bound` on all 10, no `Released`/orphaned entries left.

| Component(s) | Volume | Storage class | EFS-side path | Mount path (in container) | Confirmed live |
|---|---|---|---|---|---|
| `m8flow-redis` | `redis-data` | `efs-demo` (dynamic, isolated, unnamed access point) | `/demo/pvc-<uuid>` (opaque, CSI-generated) | `/data` | ✅ |
| `m8flow-minio` | `data` | `efs-demo-static` (static, named `data` access point) | `/demo/data` | `/data` | ✅ — buckets recreated after the migration, read/write verified |
| `m8flow-backend`, `m8flow-celery-worker`, `m8flow-nats-consumer` | `process-models` | `efs-demo-static` (static, named `process_models` access point, **shared** — `ReadWriteMany`) | `/demo/process_models` | `/app/process_models` — same path on all three, matching each app's own `bpmnSpecAbsoluteDir` config | ✅ — verified with a real write-then-read test across all three, at the app's actual configured path (see §6 for why the first test at the old, mismatched path wasn't sufficient) |
| `m8flow-backend`, `m8flow-celery-worker`, `m8flow-nats-consumer` | `templates` | `efs-demo-static` (static, named `templates` access point, **shared** — `ReadWriteMany`) | `/demo/templates` | `/app/templates` — same path on all three, matching each app's own `templates.storageDir` config | ✅ — same test |
| `m8flow-connector-proxy` | `smtp-attachments` | `efs-demo-static` (static, named `smtp_attachments` access point) | `/demo/smtp_attachments` | `/email_attachments` | ✅ |
| `m8flow-nats` | `nats-data` | `efs-demo-static` (static, named `nats_data` access point, dedicated) | `/demo/nats_data` | `/data/nats` | ✅ |
| `m8flow-nats-ui` | `nats-ui-data` | `efs-demo-static` (static, named `nats_ui_data` access point, dedicated) | `/demo/nats_ui_data` | `/db` | ✅ |
| `m8flow-notification-worker` | `process-models` and `templates` (two mounts, **one PVC**) | `efs-demo-static` (static, named `notification_worker_data` access point, dedicated) | `/demo/notification_worker_data` | `/data/process_models` (`subPath: process_models`), `/data/templates` (`subPath: templates`) — same PVC mounted twice, split via `subPath` since this component gets one dedicated access point, not two | ✅ — write test confirmed the two subdirectories are isolated from each other |
| `m8flow-celery-flower` | — | none (`persistence.enabled=false`) | — | — | ephemeral `emptyDir`, deliberate — holds no data that needs to survive a restart |
| `m8flow-n8n` | `n8n-data` | `efs-demo-static` (static, named `n8n_data` access point, dedicated) | `/demo/n8n_data` | `/home/node/.n8n` | ✅ — installed 2026-07-30, mount confirmed live (`df -h /home/node/.n8n` shows the real NFS mount, DB migrations ran and wrote to it) |

**Full raw access-point reference (2026-07-30)** — every access point that actually exists on `fs-04fbdf8906d3bf3e5` right now, confirmed live via `aws efs describe-access-points`, cross-referenced against `kubectl get pv -o custom-columns=...` to see which are genuinely bound to something vs. orphaned:

| Access Point ID | Name (if any) | EFS-side path | Component | Status |
|---|---|---|---|---|
| `fsap-0826a4739650563a2` | `m8flow-ap-demo` | `/demo` | — (root anchor) | Not mounted by any pod — just lets dynamic provisioning nest under it |
| `fsap-00946eba7a8a92ab4` | `m8flow-ap-demo-templates` | `/demo/templates` | backend + celery-worker + nats-consumer | ✅ In use (shared) |
| `fsap-08f50deb3121508da` | `m8flow-ap-demo-process-models` | `/demo/process_models` | backend + celery-worker + nats-consumer | ✅ In use (shared) |
| `fsap-0e7bb9001bd44a3d6` | `m8flow-ap-demo-smtp-attachments` | `/demo/smtp_attachments` | connector-proxy | ✅ In use |
| `fsap-0f9f94bb69142eab9` | `m8flow-ap-demo-data` | `/demo/data` | minio | ✅ In use |
| `fsap-05854ba57c3a0b6f4` | `m8flow-ap-demo-nats-data` | `/demo/nats_data` | nats | ✅ In use |
| `fsap-0774f15328e5dcfdf` | `m8flow-ap-demo-notification-worker-data` | `/demo/notification_worker_data` | notification-worker | ✅ In use |
| `fsap-0a71be1be3df7e65f` | `m8flow-ap-demo-nats-ui-data` | `/demo/nats_ui_data` | nats-ui | ✅ In use |
| `fsap-04b445cb17894ac22` | `m8flow-ap-demo-n8n-data` | `/demo/n8n_data` | n8n | ✅ In use |
| `fsap-0c87645230b972c0e` | *(none — dynamic)* | `/demo/pvc-3a0abc05-97a9-4f5b-84e5-4d2e036078e5` | redis | ✅ In use — `Bound`, PV `pvc-3a0abc05-...`, claimed by `demo/redis-data-m8flow-redis-0` |
~~`fsap-0bed10fead9fc2e6d` | *(none — dynamic)* | `/demo/pvc-451df044-c8e8-48cc-bba9-e3a6df618e06` | — | Orphaned~~ — **deleted 2026-07-30** (`kubectl delete pv` + `aws efs delete-access-point`). Was claimed by `redis-data-m8flow-redis-0` in the now-deleted `m8flow-install-test` namespace (the earlier fresh-install verification test); never cleaned up when that namespace itself was torn down.
~~`fsap-0f685db0a0ebeb259` | *(none — dynamic)* | `/demo/pvc-d2bf92f6-c6bb-4243-b3ba-d2f84e58c305` | — | Orphaned~~ — **deleted 2026-07-30**, same story, `minio-data-m8flow-minio-0`'s copy from that same test.

Both confirmed gone via `aws efs describe-access-points` (down to the expected 10) and `kubectl get pv` (every remaining PV shows `Bound`, none `Released`).

Wiring on the Helm side uses each chart's existing (previously unused)
`<volume>.persistence.existingClaim` field — `m8flow-backend`'s/
`m8flow-nats-consumer`'s/`m8flow-celery-worker`'s `processModels`/
`templates` blocks (all three the same shape), `m8flow-connector-proxy`'s/
`m8flow-nats`'s/`m8flow-nats-ui`'s generic `persistence` block — pointed at
the PVC names in `efs-shared-volumes.yaml`.
`m8flow-notification-worker` uses its own `processModels`/`templates`
blocks like backend, but points **both** at the *same* PVC
(`m8flow-demo-notification-worker-data`) with different `persistence.
subPath` values (`process_models`/`templates`) — this component only gets
one dedicated access point on ECS, not two, so the chart's
`templates/deployment.yaml` was extended to actually apply
`persistence.subPath` in its `volumeMounts` (previously defined in
`values.yaml` but never wired into the template — dead config). `m8flow-
minio`'s PVC (`minio-data-m8flow-minio-0`) is named to exactly match what
its StatefulSet's `volumeClaimTemplates` entry would generate on its own
(`<template-name>-<statefulset-name>-<ordinal>`) — pre-creating it under
that name means the StatefulSet
controller adopts the existing PVC instead of dynamically provisioning a
new one, with zero chart changes needed on `m8flow-minio`'s side.

**None of the actual PVC names above are chart *defaults*** — every chart's
`persistence.existingClaim` (or `processModels`/`templates` equivalents)
default to `""`. The real names only ever exist as the explicit `--set`
flags in this section's install commands. This is deliberate, not an
oversight: matches how every other environment-specific value in this repo
works (`databaseUri`, `keycloak.url`, etc. — see §4a), and a `required(...)`
guard now enforces it (§6) — `helm install`/`upgrade` fails immediately
with a specific message if `persistence.enabled=true` and `existingClaim`
is left empty, rather than either a cryptic Kubernetes schema error or
silently falling back to ephemeral storage. Always copy the exact flags
from this section, on every install *and* every upgrade that doesn't use
`--reuse-values` with those flags already baked into the release.

**Genuinely undetected bugs found getting this working for real**, all
fixed (full writeup in §6): `m8flow-backend`'s `process-models`/
`templates` volume mounts were attached to the **nginx sidecar container**
instead of the actual app container; `m8flow-backend` and `m8flow-celery-
worker` both used a `subPath` on their mount that `m8flow-nats-consumer`
didn't, which — since all three are meant to see the *same* files — would
have silently put backend/celery-worker's data one directory level deeper
than what nats-consumer reads, i.e. they'd never actually share anything
despite all pointing at the same PVC; `m8flow-connector-proxy`'s
mount path (`/app/data/email_attachments`) didn't match what the app
itself is configured to read from (`smtp.AttachmentsUserAccessDir:
/email_attachments`) at all; and — the one that slipped past an earlier
round of verification entirely — `m8flow-backend`/`m8flow-celery-worker`/
`m8flow-nats-consumer`'s corrected mount paths (`/app/data/process_models`/
`/app/data/templates`) still didn't match what each app was actually
*configured* to read/write from (`/app/process_models`/`/app/templates`),
caught only by cross-referencing the live ECS reference deployment's real
container mount paths — a shared-mount write-then-read test that writes
directly into the mount point (rather than through the app's own
configured path) proves the mount works, not that the app uses it. None of
these were visible before because persistence was off everywhere until
this pass — an unmounted/wrong-path volume just means the app writes to
its own ephemeral local filesystem, which "works" until something actually
needs the files to be shared or durable.

**MinIO migration note**: migrating `m8flow-minio` from the old dynamic
PVC to the new static one required deleting its old (confirmed-empty,
0 objects in both buckets) PVC and recreating the two buckets after —
MinIO's own bucket metadata lives on the data volume, so a genuinely new
volume means genuinely new (empty) buckets, not just a mount-path change.
Confirmed via `mc du --recursive` before migrating, and `mc mb` + a real
write/read/delete test after.

**Cleanup done as part of this pass**: `reclaimPolicy: Retain` (deliberate
— protects data from an accidental PVC delete) meant every past reinstall
of `m8flow-redis`/`m8flow-minio` had left its old PV + EFS access point
behind in `Released` state. Found and removed 7 orphaned `Released` PVs
and their underlying EFS access points (`aws efs delete-access-point`) —
confirmed each was empty before deleting. If you see `Released` PVs
again later, same treatment: confirm the data's disposable first
(`kubectl get pv <name> -o yaml` for its `csi.volumeHandle`, i.e. the
access point ID, to inspect via `aws efs` / a debug pod before deleting).

### Why `efs-demo` works and `gp2` doesn't

Checked both StorageClass objects and the actual CSI driver pods running
in `kube-system`:

- `efs-demo` → provisioner `efs.csi.aws.com` → the
  `efs-csi-controller`/`efs-csi-node` pods are actually running in
  `kube-system`. Real driver, real provisioning.
- `gp2` → provisioner `kubernetes.io/aws-ebs`, the legacy *in-tree* AWS
  EBS driver. This cluster runs **Kubernetes 1.36**, and in-tree
  cloud-provider volume plugins (including this one) were fully removed
  starting **Kubernetes 1.27** as part of the CSI migration. There's no
  `ebs-csi-*` pod anywhere in `kube-system` — nothing implements that
  provisioner on this cluster at all. The `gp2` StorageClass object still
  exists (comes as an EKS default, or applied by Terraform), but any PVC
  that references it just sits `Pending` forever — no controller is
  listening for it. `ProvisioningFailed`/stuck-`Pending` on `gp2` is
  expected, not a bug to chase.

**Why a StorageClass is needed at all**: Redis and MinIO both hold data
that has to survive a pod restart (Redis's dataset, MinIO's actual bucket
contents) — an `emptyDir` gets wiped every time the pod is rescheduled,
which would mean losing cached data / uploaded files on every restart. A
`PersistentVolumeClaim` is how a pod asks for real, durable disk; the
`StorageClass` is what tells Kubernetes which backend to actually
provision that disk from (EFS network filesystem vs EBS block volume, in
this case) when the PVC is created. `gp2` would be the more conventional
choice for something like Redis (lower-latency block storage vs EFS's NFS
-based semantics), but since there's no EBS CSI driver installed on this
cluster, `efs-demo` is the only one that actually works right now — a
genuine environment gap, not a chart bug. If a component's real
production sizing later needs an EBS-backed StorageClass, that requires
provisioning the EBS CSI driver first (a `m8flow-deployment` Terraform
change, same pattern as the existing EFS CSI driver in `modules/eks`).

Don't rely on cluster-default behavior for persistence (there isn't one
configured, and `gp2` — often the implicit default on other EKS clusters —
doesn't work here anyway). For a genuinely new, private-to-one-component
volume, set `persistence.storageClass=efs-demo` explicitly (dynamic,
isolated). For anything that needs a fixed, known path — especially
anything shared across components — use `efs-demo-static` via
`existingClaim`, pointed at one of the PVCs in `m8flow-deployment/k8s/
efs-shared-volumes.yaml`, not a fresh dynamically-provisioned one.

### RDS — what it is, what uses it, and how

**RDS** here is a single managed **PostgreSQL** instance
(`m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432`,
`db.t3.micro`, provisioned by `m8flow-deployment/modules/rds`, private —
only reachable from inside the VPC, not the public internet). Unlike EFS
(shared files) or Redis/NATS (in-cluster, ephemeral-by-default), this is
the one piece of state in the whole deployment that was deliberately kept
**outside** the Kubernetes cluster entirely — a database shouldn't live
or die with a pod's lifecycle, and running Postgres well inside Kubernetes
(replication, backups, failover) is a much harder problem than just paying
AWS to manage it.

**One instance, two logical databases**, both already created on it:

| Database | Used by |
|---|---|
| `m8flow` | `m8flow-backend`, `m8flow-celery-worker`, `m8flow-nats-consumer`, `m8flow-notification-worker` — all five share the *same* database and the *same* Alembic migration chain (see the image-tag-skew bug in §6 for why that matters: whichever one migrates most recently sets the schema version for all of them) |
| `m8flow_keycloak` | `m8flow-iam` (Keycloak) — its own separate schema, realm/client/user data, entirely independent of the `m8flow` app database |

**How each chart connects**: every app-side chart takes a full
`postgresql://` connection URI as a required value (`backend.databaseUri`
on backend/nats-consumer/notification-worker, `database.uri` on
celery-worker — an inconsistent key name across charts, not a bug, see
§6) — there's no in-chart database-provisioning logic anywhere, these
charts only ever *connect* to an already-existing RDS instance and
already-existing database/role. `m8flow-iam` connects differently, via
Bitnami-style `externalDatabase.*` fields (`host`/`port`/`database`/
`user`/`password`) instead of a single URI string — same instance, same
`postgres` role, just a different chart convention. The master `postgres`
role's password is not a chart-managed secret at all — it's fetched
directly from **AWS Secrets Manager** at install time (`RDS_SECRET_ARN`/
`RDS_PASSWORD` in every install command in §5), because Terraform's own
`aws_db_instance` with `manage_master_user_password = true` auto-rotates
and stores it there, outside any Kubernetes Secret this repo manages.

**Why connections fail if you get this wrong**: since `helm install` now
has `required(...)` guards on `databaseUri`/`database.uri`/
`externalDatabase.*` (§4a/§6), a missing DB URI fails the install
immediately with a specific error rather than deploying a pod that
crash-loops once it actually tries to query. A *wrong* URI (bad password,
wrong host) still deploys successfully — Kubernetes has no way to
validate a connection string at apply time — and only surfaces at the
pod's own startup/health-check log, so `kubectl logs` on the affected pod
is always the first thing to check, not `kubectl get pods` alone.

**Backups/durability**: `rds_backup_retention_period`,
`rds_deletion_protection`, `rds_multi_az`, and `rds_skip_final_snapshot`
are all Terraform variables in `m8flow-deployment/envs/shared` — check
that repo's `terraform.tfvars` for the live values rather than assuming
production-safe defaults; a `demo` environment may reasonably have these
set more permissively (e.g. `skip_final_snapshot=true`,
`multi_az=false`) than a real production instance should.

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

**`cannot reuse a name that is still in use`** — only possible with a bare
`helm install`, not the `helm upgrade --install` form every command in this
guide now uses. That's one of the reasons `--install` is the standard,
idempotent form: it gracefully retries a release stuck in a failed state
from a previous partial install instead of refusing outright. If you're
still hitting this error, you're running a bare `helm install` somewhere
instead of the documented command — switch to it, or if the release is
genuinely stuck (`helm upgrade --install` itself now failing repeatedly),
`helm uninstall <release> -n demo` first, then retry.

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

**`m8flow-backend` (or any of its four siblings) crash-loops right after a
restart with `Can't locate revision identified by '<revision-id>'` in the
"Running M8Flow migrations" step** — Alembic version skew between the
backend-family charts (§6). Check `kubectl get deploy -n demo -o
jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'`
across `m8flow-backend`, `-nats-consumer`, `-celery-worker`,
`-celery-flower`, `-notification-worker` — if `image.tag` differs across
any of them, that's the bug; align them all on the same tag (the newest
one) and restart backend last, since it's the one whose migration check
actually runs on every startup.

**Login redirects to `https://<domain>:6842/...` and the browser can't
connect** — Keycloak's `hostnameStrict`/`KC_HOSTNAME` scheme bug (§6).
Confirm with `curl http://m8flow-iam:6842/realms/m8flow/.well-known/openid-configuration`
from an in-cluster pod (`kubectl run ... --image=curlimages/curl -- sleep
300`, then `kubectl exec`) — if `issuer`/`authorization_endpoint` show a
`:6842` port or a `http://` (not `https://`) scheme, `hostnameStrict` isn't
`true` or `KC_HOSTNAME` isn't a full URL. Fixing either requires a
StatefulSet restart (`kubectl rollout restart statefulset/m8flow-iam -n
demo`) — a plain `helm upgrade` alone updates the ConfigMap but Keycloak
only reads its env at container start.

**OAuth `redirect_uri` shows up as `http://<domain>:443/...`** (wrong
scheme, and a stray port that doesn't belong to that scheme) — the nginx
sidecar's `X-Forwarded-Proto` bug (§6), on `m8flow-backend` or
`m8flow-celery-flower` specifically (the two charts with an nginx sidecar
in front of the app). Check `kubectl logs <pod> -c nginx` for the sidecar's
own access log line and compare the `upstream:` URL it's proxying to
against what the app container logs as the "Redirect URL requested of open
ID provider" — if nginx's `proxy_set_header X-Forwarded-Proto` line reads
`$scheme` instead of `$http_x_forwarded_proto`, that's the bug.

**A request behind the shared ALB returns a clean HTTP 200 with what looks
like a real page, but it's the wrong app entirely** (e.g. Keycloak's login
URL returns the frontend's `index.html`, identifiable by the same JS/CSS
asset filenames the frontend serves at `/`) — an ALB routing-priority gap,
not an application bug. A 200 response proves nothing about *which* target
group answered. Confirm with `aws elbv2 describe-rules --listener-arn
<arn> --query "Rules[].{Priority:Priority,AllConditions:Conditions[].Values,Target:Actions[0].TargetGroupArn}"`
against the real ALB (find it via `aws route53 list-resource-record-sets
--hosted-zone-id Z1034023JNSNU37GIDOT --query
"ResourceRecordSets[?Name=='<your-domain>.']"` to get the exact ALB DNS
name, then `aws elbv2 describe-load-balancers` to get its ARN) — if the
path you expect to see isn't in the rule list at all, the Ingress object
never actually got the value you think it has. `kubectl get ingress
<name> -o yaml` shows the *live* rendered paths; if they don't match the
chart file, see the `--reuse-values` entry above — this is almost always
the same root cause.

**Login through Keycloak succeeds, then the app returns `401 invalid_tenant`
with a UUID in the message** — the seeded tenant/Keycloak Organization ID
mismatch (§4b/§6/§7), which `m8flow-backend`'s `tenant-sync` hook Job
should have already reconciled automatically. First check whether it ran
and what it found: `kubectl logs -n demo job/m8flow-backend-tenant-sync`
(if the Job's already been cleaned up by its `hook-succeeded` policy and
you need to see it again, `helm upgrade m8flow-backend charts/m8flow-backend
-n demo --reuse-values` re-triggers it). If its log says it's still waiting
on a precondition (Keycloak unreachable, table not created yet), it'll
self-heal on the next upgrade. If `tenantSync.enabled` was set to `false`,
or the Job's logs show it actually ran and matched but you're still seeing
the error, compare `SELECT id FROM m8flow_tenant` against `kcadm.sh get
organizations -r m8flow` directly (commands in §4b) to confirm whether
they're actually still out of sync.

**Login succeeds but a later action returns `500` /
`ValueError: KEYCLOAK_ADMIN_PASSWORD or M8FLOW_KEYCLOAK_ADMIN_PASSWORD must
be set for realm creation.`** — `keycloak.adminUser`/`adminPassword` (or
`m8flowIam.adminUser`/`adminPassword` on celery-worker/celery-flower)
couldn't be resolved on whichever backend-family release actually handled
the request. As of this pass this should auto-resolve via `lookup` against
`m8flow-iam`'s Secret (§4a) as long as `m8flow-iam` is installed in the
same namespace under release name `m8flow-iam` — if you're still hitting
this, either that assumption doesn't hold in your environment (different
namespace/release name — set the value explicitly instead) or the pod is
running an older image predating this fix. This is Keycloak's master-realm
bootstrap admin, not the OIDC client secret. After fixing, `kubectl rollout
restart` (these charts have no checksum-based auto-restart on Secret
changes — a plain `helm upgrade` updates the Secret object but not the
already-running pod's env).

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

**Every component is deployed and healthy, and a real user has logged in
successfully end to end through the real domain.** See §2 and §13 for
current state and honest gaps. What's left, roughly in priority order:

1. ~~Give secrets (§4) a durable home~~ — **done**. AWS Secrets Manager,
   Terraform-managed container in `m8flow-deployment`
   (`envs/shared/app-secrets.tf`), populated from the already-live values —
   no rotation, no redeployment. Was the single biggest operational risk in
   this doc; see §13 for the updated assessment.
2. ~~Add TLS to the ALB~~ / ~~decide on a real domain + Route53 record~~ —
   **done**. `demo.m8flow.ai` is live, ACM-issued cert, HTTP redirects to
   HTTPS, Keycloak's OAuth redirect URIs updated to match. `qa.m8flow.ai`
   (the old ECS deployment, different region) was left completely
   untouched. See §12 for the full setup and §13 for the updated
   assessment.
3. ~~Deploy `celery-flower`~~ — done, confirmed healthy (§5/§6).
4. ~~Author a chart for `notification-worker`~~ — done, confirmed healthy
   (§5/§6/§7). Turned out to just be another entrypoint into the same
   `m8flow-backend` image, not a separate service.
5. ~~Author a Helm chart for `mcp-server-service`~~ — done, confirmed
   healthy (§5/§6), `GET /health` returns 200. Not exposed externally yet
   (no ingress wired) — see §5 for what that needs.
5b. ~~Author Helm charts for `jira-mcp` and `n8n`~~ — done (2026-07-29, §5).
   The earlier note above claiming these had "no image or source at all"
   was wrong by this point — both were already running in the QA ECS
   cluster (confirmed via `aws ecs list-task-definition-families`), just
   never ported to a Helm chart here. `helm template`-validated against
   the real QA task definitions field-for-field. Installed into the
   `demo` namespace the next day (2026-07-30) — both confirmed healthy,
   see §5.
5a. ~~Install `m8flow-nats-ui`~~ — done, confirmed healthy (§5). The chart
   already existed in this repo, just had never been installed — hit and
   fixed the same `volumeClaimTemplates`-on-Deployment bug every other
   chart with persistence needed worked around.
6. ~~Codify every manual `helm`/`kubectl`/`aws` fix into chart code~~ —
   done, this pass. Every chart-default bug found across two passes is now
   the actual default (§6); every genuinely-required secret/URL fails
   `helm install` fast instead of deploying broken (§4a); the two
   remaining cross-component manual steps (Keycloak admin credential
   handoff, tenant/Organization ID sync) are both automated in-chart now
   (§4a/§4b). A fresh `helm install` of every chart in this repo, in the
   order §5 lists, should reach a working, logged-in-capable state without
   hitting any of the issues either pass found — see §2's honest caveat on
   what "flawless" does and doesn't cover here.
7. Re-enable MinIO's disabled sync jobs (`fetchUpstream`,
   `processModelsSync`, `templateSync`, `smtpAttachments`,
   `slackAttachments`) once real source config (rclone remotes, etc.)
   exists for them.
8. ~~Decide whether NATS needs real persistence~~ — done, this pass.
   `m8flow-nats` and `m8flow-nats-ui` are both now backed by real,
   dedicated EFS volumes (`nats_data`, `nats_ui_data` — §8), not
   `emptyDir`. Message/stream durability across pod restarts is real now;
   turning this into a StatefulSet is still a separate, not-yet-needed
   step if multi-replica NATS is ever required.
9. Scale beyond `replicaCount: 1` and enable HPA once there's real load to
   justify it — see §13 for exactly what's single-replica right now.
10. NetworkPolicies / namespace isolation, monitoring/alerting, and
   tightening the EKS public endpoint CIDR are `m8flow-deployment`'s
   follow-ups, not this repo's — see that repo's own docs and §13 below.
   **Not verified this session — this repo's Terraform hasn't been audited
   for the same "does a fresh clone install without manual fixes" property
   that `m8flow-charts` has now been through twice.** Don't assume it's
   equally flawless without checking.
11. Add a WAF or IP allowlist on the ALB now that `demo.m8flow.ai` is a
   real, memorable hostname rather than an unguessable ALB DNS name.

---

## 12. How to access everything

**As of 2026-07-27, this is done and real** — `demo.m8flow.ai` is a live
Route53 record, TLS is real (ACM-issued cert, HTTP redirects to HTTPS),
and Keycloak's OAuth redirect URIs point at the real domain. No more
placeholder hostname, no more `curl --resolve` needed.

**Frontend (the UI)**: `https://demo.m8flow.ai/` — verified end to end in a
real browser: lands on the app shell, redirects into Keycloak's actual
single-page username/password login form (not a broken redirect, not the
wrong app — see §6 for the 4-bug chain that used to break this), and login
completes successfully.

**Backend API**: `https://demo.m8flow.ai/api/v1.0/status` (health check)
— same ALB, same domain, path-based routing.

**Keycloak admin console**: `https://demo.m8flow.ai/admin/` (redirects to
`/admin/master/console/`) — log in with the master-realm bootstrap admin
(`kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN}'
| base64 -d` for the username, `...KEYCLOAK_ADMIN_PASSWORD...` for the
password). **Not** `/auth/` — that's a pre-17 Keycloak convention (the old
"WildFly distribution" served everything under `/auth`). Keycloak 26 (the
"Quarkus distribution", what this chart runs) has no `/auth` prefix at all.
`https://demo.m8flow.ai/auth/` on this domain actually resolves to the
**frontend app** (falls through to its catch-all `/*` ALB rule, since
`/auth` isn't one of Keycloak's ingress paths) — it returns a normal-looking
200, which is what makes this easy to miss; compare the JS bundle filename
in the page source against `/` to confirm.

**Celery Flower** (task/worker monitoring UI): `https://demo.m8flow.ai/flower/`
— basic-auth protected (Flower has zero auth by default and exposes task
args/results/worker control, so this matters). Retrieve credentials:

```bash
kubectl get secret m8flow-celery-flower -n demo -o jsonpath='{.data.M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH}' | base64 -d
```

Format is `user:password` — username defaults to `admin` unless
`celery.flower.basicAuthUser` is set. Auto-generated on first install,
preserved across upgrades.

**MCP server**: `https://demo.m8flow.ai/mcp/` — health check at
`https://demo.m8flow.ai/mcp/health`. No basic auth (this one's meant for
programmatic/agent clients, authenticating via its own OIDC/bearer-token
flow, not a human browsing to it).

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

**Correction — this section was stale.** An earlier version of this doc said
Keycloak's admin console was "not currently exposed outside the cluster,
port-forward only." That was true when it was written, but the §6/§9 fixes
that added `m8flow-iam`'s ingress (`/realms/*`, `/admin/*`, `/resources/*`,
`/robots.txt`, all on the shared ALB) superseded it without this passage
being updated — confirmed stale by checking `kubectl get ingress -n demo`
directly rather than trusting the doc's own earlier claim. **The admin
console is live on the public ALB right now**: `https://demo.m8flow.ai/admin/`
(§12 above already documents this correctly — this passage just never got
reconciled with that one).

**Worth flagging explicitly, not just quietly correcting**: this means
Keycloak's admin console — the interface that can create/modify realms,
clients, and users — sits on the same internet-facing, no-WAF, no-IP-allowlist
ALB as the rest of the app (§13 already calls out the missing WAF/allowlist
as a gap; this is a concrete reason it matters more than it might look).
Protected only by the admin account's password strength, nothing at the
network layer. If you want it off the public path instead, remove
`m8flow-iam`'s ingress (or narrow its `ingress.path`/`extraPaths`) and fall
back to `kubectl port-forward -n demo svc/m8flow-iam 6842:6842` for
admin-only access — the same "internal admin tool, not user-facing"
treatment already used for MinIO's console and `nats-ui` (see the callout
right after this one).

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

**"Platform admin sign in" (the frontend's separate master-realm login
button) — confirmed working end to end** with the credentials above, as of
this pass. It previously failed two ways in sequence, both fixed (§6):
first `Invalid parameter: redirect_uri` (the master-realm OIDC client this
flow needs didn't exist in this deployment at all), then, once that was
fixed, `NotAuthorizedError` on every API call (the `super-admin` realm role
wasn't being granted/wasn't reaching the token). Both are now handled by
`m8flow-backend`'s `masterAdminClientSync` Helm hook Job — automatic on
every install/upgrade, no manual step. **Worth flagging to the app/dev
team**: this Job reimplements (via Keycloak's Admin REST API) the same
client/role provisioning logic already written, in bash against
`kcadm.sh`, in `m8flow-backend/bin/ensure_keycloak_master_super_admin.sh`
— but that script is only ever invoked from the app repo's local
`docker-compose.yml`, never packaged anywhere this chart could reuse
directly. There are now two independent implementations of the same
logic; if the dev team ever changes what that client/role setup needs,
only their copy updates automatically.

**MinIO console**: not exposed outside the cluster either — `ClusterIP`
only (ports 9000 API / 9001 console). `kubectl port-forward -n demo
svc/m8flow-minio 9001:9001` and retrieve admin credentials from the
`m8flow-minio` Secret (`kubectl get secret m8flow-minio -n demo -o
jsonpath='{.data}'` to see key names — this repo's docs on MinIO admin
creds are in §4).

**NATS monitoring** (port 8222) and **NATS UI** (`m8flow-nats-ui`, installed
and healthy — §5): same pattern, `kubectl port-forward -n demo
svc/m8flow-nats-ui 31311:31311`, then `http://localhost:31311/`.

**Deliberately kept off the public ALB, not an oversight**: `nats-ui` is an
internal operational tool (broker streams/consumers/messages), not
something any real user of the app ever needs to reach — same category as
the MinIO console above. Putting it on the shared, no-WAF, no-IP-allowlist
ALB (§13) would add public attack surface (NATS subject names, message
metadata, stream configuration) for zero user-facing benefit. Keep it
`port-forward`-only; if a team genuinely needs frequent access, a
VPN/bastion path or an IP-allowlisted separate ALB rule is the right
upgrade, not adding it to the same public path frontend/backend/Keycloak
are on.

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
- ~~Secrets have no durable home~~ — **fixed** (§4, §11 #1). AWS Secrets
  Manager now holds the encryption key, session key, OIDC client secret,
  and MinIO admin credentials (Terraform-managed container in
  `m8flow-deployment`); NATS and Keycloak admin credentials are backed up
  there too, on top of their existing chart-internal `lookup`-based
  durability. If this namespace/cluster were deleted and recreated today,
  the one genuinely catastrophic loss scenario (an unrecoverable
  `backend.encryptionKey`, permanently orphaning encrypted data) no longer
  applies — the value survives independently of the cluster's lifecycle.
  Restoring from a full namespace loss would still need someone to
  re-`helm install` everything pointing at the Secrets Manager values (not
  yet automated/scripted as a single "restore" command) — that's real
  remaining work, just no longer *data-loss* risk.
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
  carries anything sensitive. **Concretely, this includes Keycloak's admin
  console** (`/admin/*`, live on the same public ALB — §12) — the interface
  that can create/modify realms, clients, and users, protected only by an
  account password, nothing at the network layer. `nats-ui`'s and MinIO's
  admin/observability consoles were deliberately kept `port-forward`-only
  specifically to avoid adding to this same exposure (§12) — Keycloak's
  admin path predates that judgment call and is worth revisiting once a
  WAF/allowlist exists, or moving behind its own gate in the meantime.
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

- **Node-level autoscaling: confirmed on and working correctly.**
  `cluster-autoscaler` runs in `kube-system` (Helm-installed, IRSA-bound
  via `arn:aws:iam::653405621825:role/m8flow-eks-cluster-autoscaler-role`),
  discovers the node group via ASG tag auto-discovery
  (`--node-group-auto-discovery=asg:tag=k8s.io/cluster-autoscaler/enabled,
  k8s.io/cluster-autoscaler/m8flow-eks`), and its own logs confirm it's
  actively evaluating both scale-up (`No unschedulable pods` — nothing is
  currently blocked on capacity) and scale-down (`skipping - node group
  min size reached (current: 3, min: 3)` — it's correctly identifying
  underutilized nodes but is blocked by the node group's own `min_size`
  floor, not malfunctioning). Real utilization confirmed low
  (`kubectl describe nodes`): ~21–34% CPU requests, ~15–17% memory
  requests per node across all 3. `node_min_size`/`max_size`/
  `desired_size` are set in `m8flow-deployment`'s `modules/eks` — note
  `node_desired_size` has `lifecycle { ignore_changes }` in Terraform,
  since cluster-autoscaler owns that value live once the node group
  exists; only `node_min_size`/`node_max_size` are genuine floor/ceiling
  controls Terraform still enforces.
- **Pod-level autoscaling (HPA): every chart has an `hpa.yaml` template,
  but `autoscaling.enabled` is `false` everywhere.** Not yet turned on —
  revisit once there's a concrete signal (real traffic, a specific
  component under sustained load) to size HPA thresholds against, rather
  than guessing at CPU/memory targets with no real traffic pattern yet.
- RDS `db.t3.micro` is a real ceiling — this instance class is meant for
  light/dev workloads; expect to need a resize before any meaningful
  concurrent usage.
- EFS (used for `process-models`/`templates` persistence where enabled)
  scales well for shared read/write access across replicas, but has
  higher per-operation latency than block storage (EBS) — matters more
  once there's real throughput, not at demo scale.
- Nothing here is a blocker to scaling later — the architecture (stateless
  app pods behind a shared ALB, external RDS, in-cluster Redis/MinIO/NATS)
  is a reasonable shape to scale from. The gaps above are things nobody
  has needed to fix yet, not structural problems with the design.
