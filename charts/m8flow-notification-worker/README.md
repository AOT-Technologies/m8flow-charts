# m8flow Notification Worker

m8flow Notification Worker listens to NATS notification topics (`m8flow.notifications.>`) and periodically executes notification sweeps (every 60s) to dispatch emails, Slack alerts, and external notifications. It reuses the core `m8flow-backend` image (`m8flow/m8flow-backend`).

## Introduction

This chart bootstraps a `m8flow-notification-worker` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-notification-worker`)
- PostgreSQL database (`m8flow-postgres`)
- `m8flow-nats` event broker release running
- `m8flow-iam` (Keycloak) installed in the same namespace
- Shared EFS persistent volume applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-notification-worker
```

2. Retrieve database, NATS, and application secrets:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-notification-worker charts/m8flow-notification-worker -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.urlForFrontend="https://demo.m8flow.ai" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  --set keycloak.url="https://demo.m8flow.ai" \
  --set keycloak.hostname="https://demo.m8flow.ai" \
  --set openId.clientId="m8flow-backend" \
  --set openId.serverUrl="https://demo.m8flow.ai/realms/m8flow" \
  --set openId.clientSecretKey="$OIDC_CLIENT_SECRET" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string processModels.persistence.subPath=process_models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string templates.persistence.subPath=templates
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 1000m
    memory: 2Gi
  requests:
    cpu: 250m
    memory: 512Mi
```

## Persistence

`m8flow-notification-worker` binds to a dedicated EFS PVC (`m8flow-demo-notification-worker-data`), mounted with subPaths:

- **Process Models**: `/data/process_models` (subPath: `process_models`)
- **Templates**: `/data/templates` (subPath: `templates`)

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of worker replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository (shares backend image) | `m8flow/m8flow-backend` |
| `image.tag` | Image tag (must match backend family) | `1.0.6-rc` |
| `backend.databaseUri` | PostgreSQL connection string | `""` (Required) |
| `backend.encryptionKey` | 32-character AES/Fernet raw encryption key | `""` (Required) |
| `nats.url` | NATS connection URL with credentials | `""` (Required) |
| `backend.swUpgradeDb` | Run database schema migration on startup | `true` |
| `backend.m8flowUpgradeDb` | Run m8flow schema migration on startup | `true` |
| `openId.clientId` | Keycloak OIDC client ID | `"m8flow-backend"` |
| `openId.serverUrl` | Keycloak realm URL | `""` (Required) |
| `processModels.persistence.enabled` | Enable persistence for process models | `true` |
| `processModels.persistence.existingClaim` | Existing PVC | `"m8flow-demo-notification-worker-data"` |
