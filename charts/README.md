# Deploying m8flow

m8flow is a set of charts installed into one namespace. This guide installs
them in the right order, with the commands and the smallest values that work.
Each chart's own README (linked from the [repository README](../README.md#charts))
lists every value it accepts.

The examples use the AWS Load Balancer Controller for ingress, as AOT's own
environments do. With another ingress controller, change the ingress class,
the annotations and the path syntax (see [Routing](#routing)).

- [1. What you need](#1-what-you-need)
- [2. Settings](#2-settings)
- [3. Storage](#3-storage)
- [4. Secrets](#4-secrets)
- [5. Install, in order](#5-install-in-order)
- [6. Check it works](#6-check-it-works)
- [7. After the first install](#7-after-the-first-install)
- [Upgrading to a new m8flow release](#upgrading-to-a-new-m8flow-release)
- [Optional components](#optional-components)
- [Uninstalling](#uninstalling)

## 1. What you need

| Need | Notes |
|------|-------|
| Kubernetes 1.25 or later | AOT runs EKS 1.36 |
| Helm 3.8 or later | Helm 4 recommended; charts are pulled from `oci://ghcr.io/aot-technologies/m8flow-charts` |
| An ingress controller | The examples use the AWS Load Balancer Controller (`ingressClassName: alb`) |
| One hostname with a TLS certificate | Everything is served from it by path, for example `m8flow.example.com` |
| PostgreSQL | Two databases, each with its own login: one for the backend, one for Keycloak. Never the server's admin login |
| ReadWriteMany storage | Two volumes shared by the backend and the workers (EFS, NFS, Azure Files, Filestore...) |
| ReadWriteOnce storage | NATS (a claim you create) and Redis (provisioned from the default StorageClass) |
| An m8flow release tag | Images are on Docker Hub under [`m8flow`](https://hub.docker.com/u/m8flow). All images of one release share the tag |

### Routing

All components share one hostname. With the AWS Load Balancer Controller,
every ingress joins one load balancer through
`alb.ingress.kubernetes.io/group.name`, and `group.order` decides which rule
wins. The designer's catch-all `/` must come last.

| Path | Chart | ALB `group.order` |
|------|-------|-------------------|
| `/api/*`, `/v1.0/*` | `m8flow-backend` (an nginx sidecar strips `/api`) | 10 |
| `/realms/*`, `/resources/*`, `/admin/*`, `/robots.txt` | `m8flow-iam` (Keycloak) | 20 |
| `/mcp`, `/mcp/*`, and its OAuth endpoints: `/.well-known/oauth-*`, `/register`, `/authorize`, `/token`, `/revoke`, `/consent`, `/select-tenant`, `/oauth/*` | `m8flow-mcp-server-service` | 40 |
| `/` | `m8flow-designer` | 100 |

With another controller, keep the same paths and make sure `/` is matched
last. The `/*` suffixes are ALB syntax; most controllers want `Prefix` paths
without them.

## 2. Settings

Every command below uses these variables. **Install each chart with its
chart name as the release name** (`m8flow-backend`, not `backend`): the charts
find each other by those names (`http://m8flow-nats:4222`, the
`m8flow-backend` ConfigMap, and so on).

```bash
export NS=m8flow                                   # namespace
export HOST=m8flow.example.com                     # public hostname
export TAG=2.0.1-rc                                # m8flow release (image tag)
export CERT_ARN=arn:aws:acm:<region>:<account>:certificate/<id>   # ALB only
export CHARTS=oci://ghcr.io/aot-technologies/m8flow-charts
```

Chart versions, kept current from each `Chart.yaml` by `make docs`. On `main`
these are the published versions:

<!-- chart-versions:start -->

```bash
export V_BACKEND=2.0.4
export V_CELERY_BEAT=1.0.2
export V_CELERY_WORKER=2.0.4
export V_DESIGNER=1.0.4
export V_IAM=1.1.5
export V_MCP_SERVER_SERVICE=1.2.3
export V_MINIO=1.1.1
export V_N8N=1.0.2
export V_NATS=1.0.2
export V_NATS_CONSUMER=2.0.3
export V_NODE_WIRE_PROXY=1.0.3
export V_NOTIFICATION_WORKER=2.0.3
export V_POSTGRESQL=1.0.2
export V_REDIS=1.0.2
export V_VAULT_PROVISIONER=1.0.2
```

<!-- chart-versions:end -->

```bash
kubectl create namespace "$NS"
mkdir -p values
```

Ingress settings shared by the four charts that have one. Each chart adds
its own `group.order` on top:

```bash
cat > values/ingress.yaml <<EOF
ingress:
  enabled: true
  ingressClassName: alb
  hostname: ${HOST}
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/group.name: m8flow
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP":80},{"HTTPS":443}]'
    alb.ingress.kubernetes.io/ssl-redirect: "443"
    alb.ingress.kubernetes.io/certificate-arn: ${CERT_ARN}
EOF
```

## 3. Storage

The backend, the Celery worker, the NATS consumer and the notification
worker all mount the same two volumes, so they need ReadWriteMany storage.
NATS needs a claim of its own. Replace the StorageClass names with yours.

```bash
kubectl apply -n "$NS" -f - <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: m8flow-process-models
spec:
  accessModes: [ReadWriteMany]
  storageClassName: <your-rwx-storage-class>
  resources: {requests: {storage: 5Gi}}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: m8flow-templates
spec:
  accessModes: [ReadWriteMany]
  storageClassName: <your-rwx-storage-class>
  resources: {requests: {storage: 5Gi}}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: m8flow-nats-data
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: <your-rwo-storage-class>
  resources: {requests: {storage: 2Gi}}
EOF
```

## 4. Secrets

Credentials never go in values files. Create these Secrets from your secret
manager (External Secrets Operator, Sealed Secrets, or a script); the
commands below show the keys each one needs. Generate every random value
with, for example, `openssl rand -hex 32`, and keep the env files out of git.

**`m8flow-nats`**: the NATS login.

```bash
kubectl create secret generic m8flow-nats -n "$NS" \
  --from-literal=M8FLOW_NATS_USER=m8flow \
  --from-literal=M8FLOW_NATS_PASSWORD="$(openssl rand -hex 24)"
```

**`m8flow-app-secrets`**: read by the backend and every worker. Write
`app-secrets.env` with these keys, then create the Secret from it:

```bash
# app-secrets.env
M8FLOW_BACKEND_DATABASE_URI=postgresql+psycopg://<user>:<url-encoded-password>@<db-host>:5432/<backend-db>
FLASK_SESSION_SECRET_KEY=<random>
M8FLOW_SECRETS_ENCRYPTION_KEY=<random>
# Secret of Keycloak's m8flow-backend client. The same value goes in the
# IAM and MCP Secrets below.
M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET=<client-secret>
M8FLOW_KEYCLOAK_MASTER_CLIENT_SECRET=<client-secret>
KEYCLOAK_ADMIN=admin
KEYCLOAK_ADMIN_USER=admin
KEYCLOAK_ADMIN_PASSWORD=<keycloak-admin-password>
M8FLOW_KEYCLOAK_ADMIN_PASSWORD=<keycloak-admin-password>
KEYCLOAK_SUPER_ADMIN_USER=super-admin
KEYCLOAK_SUPER_ADMIN_PASSWORD=<super-admin-password>
# The login from the m8flow-nats Secret, URL-encoded.
M8FLOW_NATS_URL=nats://m8flow:<nats-password>@m8flow-nats:4222
M8FLOW_NATS_TOKEN_SALT=<random>
# Shared with m8flow-node-wire-proxy.
M8FLOW_CONNECTOR_PROXY_API_KEY=<random>
```

```bash
kubectl create secret generic m8flow-app-secrets -n "$NS" --from-env-file=app-secrets.env
```

**`m8flow-iam-secrets`**: Keycloak's database login and admins. The keys
are listed in the [m8flow-iam README](m8flow-iam/README.md#credentials):

```bash
# iam-secrets.env
KC_DB=postgres
KC_DB_URL=jdbc:postgresql://<db-host>:5432/<keycloak-db>
KC_DB_USERNAME=<keycloak-db-user>
KC_DB_PASSWORD=<keycloak-db-password>
KEYCLOAK_ADMIN=admin
KEYCLOAK_ADMIN_PASSWORD=<keycloak-admin-password>
KC_BOOTSTRAP_ADMIN_USERNAME=admin
KC_BOOTSTRAP_ADMIN_PASSWORD=<keycloak-admin-password>
KEYCLOAK_SUPER_ADMIN_USER=super-admin
KEYCLOAK_SUPER_ADMIN_PASSWORD=<super-admin-password>
M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET=<client-secret>
M8FLOW_KEYCLOAK_MASTER_CLIENT_SECRET=<client-secret>
MINIO_ENDPOINT=http://m8flow-minio:9000
```

```bash
kubectl create secret generic m8flow-iam-secrets -n "$NS" --from-env-file=iam-secrets.env
```

**`m8flow-node-wire-secrets`** and **`m8flow-mcp-secrets`**: one key each
that they need, nothing more:

```bash
kubectl create secret generic m8flow-node-wire-secrets -n "$NS" \
  --from-literal=M8FLOW_CONNECTOR_PROXY_API_KEY=<same-as-in-app-secrets>
kubectl create secret generic m8flow-mcp-secrets -n "$NS" \
  --from-literal=CLIENT_SECRET=<client-secret> \
  --from-literal=M8FLOW_BEARER_TOKEN=
```

Typed on the command line, values land in your shell history; prefer
`--from-env-file` or your secret manager for real environments.

## 5. Install, in order

The order matters: Keycloak must finish setting up its realm before the
backend starts, and the backend must finish its database migrations before
the workers run.

### 5.1 Shared services: Redis and NATS

```bash
helm upgrade --install m8flow-redis "$CHARTS/m8flow-redis" --version "$V_REDIS" -n "$NS"

cat > values/m8flow-nats.yaml <<EOF
auth:
  existingSecret: m8flow-nats
persistence:
  existingClaim: m8flow-nats-data
EOF
helm upgrade --install m8flow-nats "$CHARTS/m8flow-nats" --version "$V_NATS" -n "$NS" -f values/m8flow-nats.yaml

kubectl rollout status -n "$NS" statefulset/m8flow-redis deployment/m8flow-nats
```

### 5.2 Keycloak: `m8flow-iam`

```bash
cat > values/m8flow-iam.yaml <<EOF
image:
  tag: "${TAG}"
auth:
  existingSecret: m8flow-iam-secrets
extraEnvVarsSecret: m8flow-iam-secrets
m8flowBackendUrl: https://${HOST}
m8flowBackendUrlForFrontend: https://${HOST}
extraEnvVars:
  - name: M8FLOW_KEYCLOAK_SHARED_REALM
    value: m8flow
  - name: M8FLOW_KEYCLOAK_SPOKE_CLIENT_ID
    value: m8flow-backend
  - name: M8FLOW_KEYCLOAK_ADDITIONAL_LOGOUT_REDIRECT_URIS
    value: https://${HOST}
ingress:
  annotations:
    alb.ingress.kubernetes.io/group.order: "20"
EOF
helm upgrade --install m8flow-iam "$CHARTS/m8flow-iam" --version "$V_IAM" -n "$NS" \
  -f values/ingress.yaml -f values/m8flow-iam.yaml
```

**Wait for the realm**, not just a running pod. On an empty database this
takes several minutes:

```bash
kubectl logs -n "$NS" statefulset/m8flow-iam -f | grep -m1 "Realm configuration complete"
```

### 5.3 The API: `m8flow-backend`

```bash
cat > values/m8flow-backend.yaml <<EOF
image:
  tag: "${TAG}"
existingSecret: m8flow-app-secrets
keycloakMasterAdminInit:
  image: docker.io/m8flow/m8flow-keycloak:${TAG}
config:
  KEYCLOAK_HOSTNAME: https://${HOST}
  M8FLOW_KEYCLOAK_PUBLIC_ISSUER_BASE: https://${HOST}
  M8FLOW_APP_PUBLIC_BASE_URL: https://${HOST}
  M8FLOW_FRONTEND_BASE_URL: https://${HOST}
  M8FLOW_BACKEND_URL: https://${HOST}
  M8FLOW_BACKEND_URL_FOR_FRONTEND: https://${HOST}
  M8FLOW_BACKEND_CORS_ALLOW_ORIGINS: https://${HOST}
  M8FLOW_KEYCLOAK_ADDITIONAL_LOGOUT_REDIRECT_URIS: https://${HOST}
  M8FLOW_NATS_MONITORING_URL: http://m8flow-nats:8222
  M8FLOW_BACKEND_CONNECTOR_PROXY_URL: http://m8flow-node-wire-proxy:6844
  M8FLOW_MCP_SERVER_URL: https://${HOST}/mcp
processModels:
  persistence:
    existingClaim: m8flow-process-models
templates:
  persistence:
    existingClaim: m8flow-templates
ingress:
  path: "/api/*"
  extraPaths:
    - path: /v1.0/*
      pathType: ImplementationSpecific
      backend:
        service:
          name: m8flow-backend
          port:
            number: 8080
  annotations:
    alb.ingress.kubernetes.io/group.order: "10"
    alb.ingress.kubernetes.io/healthcheck-path: /api/v1.0/healthy
EOF
helm upgrade --install m8flow-backend "$CHARTS/m8flow-backend" --version "$V_BACKEND" -n "$NS" \
  -f values/ingress.yaml -f values/m8flow-backend.yaml --timeout 15m
```

The backend runs every database migration when it starts:

```bash
kubectl logs -n "$NS" deployment/m8flow-backend -c m8flow-backend -f | grep -m1 "Running M8Flow migrations complete"
```

### 5.4 The workers

All four run the backend image, so **they use the same `$TAG`**; an older
image crash-loops once a newer one has migrated the database. The three that
read process models share one values file:

```bash
cat > values/backend-workers.yaml <<EOF
image:
  tag: "${TAG}"
existingSecret: m8flow-app-secrets
processModels:
  persistence:
    existingClaim: m8flow-process-models
templates:
  persistence:
    existingClaim: m8flow-templates
EOF
for chart in m8flow-celery-worker m8flow-nats-consumer m8flow-notification-worker; do
  var="V_$(echo "${chart#m8flow-}" | tr 'a-z-' 'A-Z_')"
  helm upgrade --install "$chart" "$CHARTS/$chart" --version "${!var}" -n "$NS" -f values/backend-workers.yaml
done

helm upgrade --install m8flow-celery-beat "$CHARTS/m8flow-celery-beat" --version "$V_CELERY_BEAT" -n "$NS" \
  --set-string image.tag="$TAG" --set existingSecret=m8flow-app-secrets
```

Celery Beat publishes the timer poll the worker runs; without it BPMN timers
never fire. It runs as exactly one instance and must never be scaled.

### 5.5 Connector proxy and MCP server

```bash
helm upgrade --install m8flow-node-wire-proxy "$CHARTS/m8flow-node-wire-proxy" --version "$V_NODE_WIRE_PROXY" -n "$NS" \
  --set-string image.tag="$TAG" --set existingSecret=m8flow-node-wire-secrets

cat > values/m8flow-mcp-server-service.yaml <<EOF
image:
  tag: "${TAG}"
existingSecret: m8flow-mcp-secrets
mcp:
  keycloak:
    url: https://${HOST}
  oidc:
    baseUrl: https://${HOST}
    issuerUrl: https://${HOST}
extraEnvVars:
  - name: ACCEPT_REALM_TOKENS
    value: "true"
  - name: ACCEPTED_TOKEN_REALMS
    value: "m8flow master"
ingress:
  annotations:
    alb.ingress.kubernetes.io/group.order: "40"
EOF
helm upgrade --install m8flow-mcp-server-service "$CHARTS/m8flow-mcp-server-service" --version "$V_MCP_SERVER_SERVICE" -n "$NS" \
  -f values/ingress.yaml -f values/m8flow-mcp-server-service.yaml
```

The MCP server checks every token's issuer against
`<mcp.keycloak.url>/realms/<realm>`, so `mcp.keycloak.url` must be the public
URL, not the in-cluster one.

### 5.6 The UI: `m8flow-designer`, last

```bash
cat > values/m8flow-designer.yaml <<EOF
image:
  tag: "${TAG}"
ingress:
  annotations:
    alb.ingress.kubernetes.io/group.order: "100"
EOF
helm upgrade --install m8flow-designer "$CHARTS/m8flow-designer" --version "$V_DESIGNER" -n "$NS" \
  -f values/ingress.yaml -f values/m8flow-designer.yaml
```

## 6. Check it works

```bash
kubectl get pods -n "$NS"                         # everything Running and Ready
for path in /api/v1.0/healthy /api/v1.0/readyz /v1.0/healthy /mcp/health; do
  printf '%-22s %s\n' "$path" "$(curl -s -o /dev/null -w '%{http_code}' "https://$HOST$path")"
done                                              # expect 200 for each
curl -s "https://$HOST/realms/m8flow/.well-known/openid-configuration" | grep -o '"issuer":"[^"]*"'
                                                  # expect https://$HOST/realms/m8flow
kubectl logs -n "$NS" deployment/m8flow-nats-consumer | grep "Subscribing to m8flow.events"
kubectl logs -n "$NS" deployment/m8flow-notification-worker | grep "Subscribing to m8flow.notifications"
```

Then open `https://$HOST/`, sign in as an admin and as a non-admin user, and
open **MCP Tools**.

## 7. After the first install

- **Seed users.** The realm is imported with six sample users (admin, editor,
  integrator, reviewer, submitter, viewer) whose passwords are public in the
  realm template. Reset each one: Keycloak admin console
  (`https://$HOST/admin/`) → realm `m8flow` → Users → the user → Credentials →
  Reset password.
- **Keep the values files** in version control (they hold no secrets) or turn
  them into Argo CD `Application`s; see
  [Using the charts with Argo CD](../README.md#using-the-charts-with-argo-cd).

## Upgrading to a new m8flow release

Set the new tag, then upgrade the backend family together, backend first so
it migrates the database before the workers start on the new code:

```bash
export TAG=<new-release>
# update image.tag (and keycloakMasterAdminInit.image) in the values files, then:
helm upgrade m8flow-iam "$CHARTS/m8flow-iam" --version "$V_IAM" -n "$NS" -f values/ingress.yaml -f values/m8flow-iam.yaml
helm upgrade m8flow-backend "$CHARTS/m8flow-backend" --version "$V_BACKEND" -n "$NS" -f values/ingress.yaml -f values/m8flow-backend.yaml --timeout 15m
# then the workers, node-wire-proxy, MCP and designer as in section 5
```

- Read each chart's changes before moving to a new chart version:
  `helm show chart "$CHARTS/<chart>" --version <version>`. A new major version
  means the upgrade needs action.
- If a CD pipeline patches images (`kubectl set image`), Helm 4's server-side
  apply sees a conflict on the image field: set `image.tag` to the running tag
  and add `--force-conflicts`.

## Optional components

| Chart | When |
|-------|------|
| [`m8flow-vault-provisioner`](m8flow-vault-provisioner/README.md) | Required when tenant secrets are kept in HashiCorp Vault (`M8FLOW_VAULT_ENABLED=true`). Same `$TAG` as the backend |
| [`m8flow-minio`](m8flow-minio/README.md) | S3-compatible storage. The next-gen application does not need it |
| [`m8flow-n8n`](m8flow-n8n/README.md) | n8n for integrations that processes call |
| [`m8flow-postgresql`](m8flow-postgresql/README.md) | In-cluster PostgreSQL for development and tests, instead of a managed database |

## Uninstalling

```bash
for r in m8flow-designer m8flow-mcp-server-service m8flow-node-wire-proxy m8flow-celery-beat \
         m8flow-notification-worker m8flow-nats-consumer m8flow-celery-worker m8flow-backend \
         m8flow-iam m8flow-nats m8flow-redis; do
  helm uninstall "$r" -n "$NS"
done
```

Persistent volume claims, the Secrets you created and the databases are left
in place. Delete them yourself once you are sure the data is no longer needed.
