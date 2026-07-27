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

What's needed per component:

| Secret | Used by | Currently |
|---|---|---|
| RDS master password | backend DB URI, Keycloak `externalDatabase.password` | AWS Secrets Manager (durable — this one's fine) |
| `backend.encryptionKey` | m8flow-backend | generated fresh this session (`Fernet.generate_key()`), **not persisted anywhere durable** |
| `flask.sessionSecretKey` | m8flow-backend | generated fresh this session (`openssl rand -hex 32`), **not persisted** |
| `backend.openIdClientSecretKey` | m8flow-backend, must match Keycloak's `m8flow-backend` client | used the **hardcoded fallback** baked into the custom Keycloak image's entrypoint script (`JXeQExm0JhQPLumgHtIIqf52bDalHz0q`, from `m8flow/docker/keycloak-entrypoint.sh`) — fine for now since nothing overrode it, but fragile: if anyone ever sets `M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET` on the Keycloak deployment, backend and Keycloak will silently disagree |
| MinIO admin credentials | `m8flow-minio` | generated fresh, saved only to local scratchpad |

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

helm install m8flow-backend charts/m8flow-backend -n demo \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="<generate — see §4>" \
  --set backend.openIdClientSecretKey="JXeQExm0JhQPLumgHtIIqf52bDalHz0q" \
  --set flask.sessionSecretKey="<generate — see §4>" \
  --set redis.host="m8flow-redis" \
  --set minio.endpoint="http://m8flow-minio:9000" \
  --set nats.enabled=true \
  --set nats.url="nats://m8flow-nats:4222" \
  --set processModels.persistence.enabled=false \
  --set templates.persistence.enabled=false
```

**This currently crash-loops — see §7, it's an image bug, not a config
problem.** The command above is the correct wiring; re-run it once the image
is fixed and it should come up clean.

### nats-consumer

Same shared config as backend, plus its own NATS-specific fields:

```bash
helm dependency update charts/m8flow-nats-consumer
helm install m8flow-nats-consumer charts/m8flow-nats-consumer -n demo \
  --set processModels.persistence.enabled=false \
  --set templates.persistence.enabled=false \
  --set nats.Url="nats://m8flow-nats:4222" \
  --set redis.host="m8flow-redis" \
  --set nats.subject="m8flow.events.>" \
  --set nats.streamName="m8flow-events" \
  --set nats.dedupTTL="86400"
  # plus the same backend.* / flask.* / redis.* fields as m8flow-backend above —
  # it imports the same app, it needs the same config.
```

`nats.subject`/`nats.streamName` above are reasonable defaults inferred from
the app's own source comments (`m8flow.events.<tenant-slug>.<event-type>`),
not values handed down by the team — confirm these are actually correct
against real usage once someone who knows the intended NATS subject
taxonomy can confirm.

### iam (Keycloak), frontend, celery-worker, celery-flower

Not yet installed — blocked behind backend actually running. When you get
there:
- **Keycloak image is wrong in the chart's defaults** — override
  `image.repository=m8flow/m8flow-keycloak` (not `m8flow/keycloak`, which
  doesn't exist) and `image.tag` to a real published tag (check
  `docker.io/m8flow/m8flow-keycloak` tags — `1.0.6-rc` was newest as of this
  writing, not the chart's default `26.3.3-debian-12-r0`).
- Keycloak's realm auto-imports from a file baked into that custom image
  (`m8flow-backend/keycloak/realm_exports/m8flow-tenant-template.json`) — no
  separate Helm-side realm-import step needed, but the entrypoint script
  that does this reads `M8FLOW_BACKEND_URL`/`M8FLOW_BACKEND_URL_FOR_FRONTEND`
  env vars to set OAuth redirect URIs correctly, which means you need a real
  reachable hostname for backend/frontend (i.e. the ALB) before Keycloak's
  realm import will produce working redirect URIs.
- Frontend and backend both default `appRoutingStrategy`/paths to a
  **shared, path-based ALB** (`/api` → backend, `/` → frontend) — set the
  same `ingress.hostname` on both plus a shared
  `alb.ingress.kubernetes.io/group.name` annotation so the AWS Load Balancer
  Controller merges them into one ALB instead of two. Also set
  `ingress.ingressClassName=alb` on both — confirmed via
  `kubectl get ingressclass` that `alb` is the registered class name in this
  cluster; the chart's default is empty and won't get picked up by the
  controller at all otherwise.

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

---

## 7. Known blockers — outside this repo's power to fix

- **`m8flow/m8flow-backend:1.0.3-rc` fails to build `mysqlclient` at
  container startup.** The image runs `uv sync` at *runtime* rather than
  baking dependencies in at build time, and `spiffworkflow-backend` depends
  on `mysqlclient`, which needs native MySQL client dev headers +
  `pkg-config` — not present in this image, even though this deployment
  uses PostgreSQL, not MySQL. Confirmed deterministic (fails identically on
  every restart, not a transient network blip during download). This
  crash-loops `m8flow-backend`, and by extension `m8flow-nats-consumer`,
  `m8flow-celery-worker`, `m8flow-celery-flower` — anything that imports the
  backend app. **Needs a fix in the `m8flow` app repo's
  `docker/m8flow.backend.Dockerfile`** (either install the missing system
  packages, or drop/relax the `mysqlclient` dependency since it's unused
  here) — not something fixable from this repo.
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
application-level Python/Java/etc traceback** — that's the image, not the
chart. Read the traceback for what it's actually complaining about before
assuming it's config-fixable; `mysqlclient`-style native build failures
inside the container at *runtime* are an image packaging problem, not
something any `--set` flag can work around.

**`cannot reuse a name that is still in use`** on `helm install` after a
previous attempt failed — the failed release left a record behind. `helm
uninstall <release> -n demo` first, then retry install (not `helm upgrade`,
since nothing installed successfully the first time).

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

Roughly in the order you'll hit them:

1. **Fix the `mysqlclient` build failure in `m8flow/m8flow-backend`'s
   Dockerfile.** Blocks backend, nats-consumer, celery-worker, celery-flower
   — the highest-leverage single fix available right now.
2. Give secrets (§4) a durable home instead of ad hoc generation.
3. Deploy Keycloak with the corrected image, get a real ALB hostname, wire
   redirect URIs correctly.
4. Deploy frontend behind the same shared ALB as backend.
5. Deploy celery-worker/celery-flower once backend is stable.
6. Author Helm charts for `mcp-server-service` (image exists), and decide
   whether `jira-mcp`/`notification-worker` need charts too or are out of
   scope for this environment.
7. Re-enable MinIO's disabled sync jobs (`fetchUpstream`,
   `processModelsSync`, `templateSync`, `smtpAttachments`,
   `slackAttachments`) once real source config (rclone remotes, etc.)
   exists for them.
8. Decide whether NATS needs real persistence (currently `emptyDir` via
   `persistence.enabled=false`) — if message durability across restarts
   matters, that's a structural change (StatefulSet), not a flag flip.
