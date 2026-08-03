# m8flow Backend API

m8flow Backend API is a Python REST API built on Flask and SpiffWorkflow that powers process execution, form management, BPMN/DMN workflow execution, and analytics for the m8flow platform.

## Introduction

This chart bootstraps a `m8flow-backend` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-backend`)
- External PostgreSQL Database (AWS RDS PostgreSQL)
- Keycloak IAM (`m8flow-iam` chart installed in the same namespace)
- Redis (`m8flow-redis` chart)
- NATS (`m8flow-nats` chart)
- MinIO (`m8flow-minio` chart)
- Shared EFS persistent volumes applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Build the chart dependencies:

```bash
helm dependency build charts/m8flow-backend
```

2. Retrieve required database, NATS, and application secrets from AWS Secrets Manager and cluster Secrets:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)

# Fetch application secrets (ENCRYPTION_KEY, SESSION_KEY, OIDC_CLIENT_SECRET) from Secrets Manager
```

3. Deploy or upgrade the chart with the release name `m8flow-backend`:

```bash
helm upgrade --install m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.openIdClientId="m8flow-backend" \
  --set backend.openIdClientSecretKey="$OIDC_CLIENT_SECRET" \
  --set backend.openIdServerUrl="https://demo.m8flow.ai/realms/m8flow" \
  --set backend.urlForFrontend="https://demo.m8flow.ai" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set keycloak.url="https://demo.m8flow.ai" \
  --set keycloak.hostname="https://demo.m8flow.ai" \
  --set nats.enabled=true \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set publicBaseUrl="https://demo.m8flow.ai" \
  --set spiffworkflow.backendUrl="https://demo.m8flow.ai" \
  --set spiffworkflow.authConfigs.zero.clientId="m8flow-backend" \
  --set spiffworkflow.authConfigs.zero.uri="https://demo.m8flow.ai/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.internalUri="http://m8flow-iam:6842/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  --set spiffworkflow.authConfigs.one.uri="https://demo.m8flow.ai/realms/master" \
  --set spiffworkflow.authConfigs.one.internalUri="http://m8flow-iam:6842/realms/master" \
  --set-string spiffworkflow.authConfigs.zero.label="M8Flow Realm" \
  --set-string spiffworkflow.authConfigs.one.label="Master" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="demo.m8flow.ai" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="10" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

## Resource Requests and Limits

The chart allows setting resource requests and limits inside the `resources` value:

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

`m8flow-backend` requires persistent storage for uploaded BPMN process models and email/form templates:

- **Process Models**: Mounted at `/app/process_models` (bound to static EFS PVC `m8flow-demo-process-models`).
- **Templates**: Mounted at `/app/templates` (bound to static EFS PVC `m8flow-demo-templates`).

Both volumes are shared with worker pods (`m8flow-celery-worker`, `m8flow-nats-consumer`, `m8flow-notification-worker`).

## Ingress & Route Configuration

When `ingress.enabled=true`, the backend API is exposed under path `/api/*`:

- **Path**: `/api/*`
- **Port**: 8000 (via nginx sidecar on port 8000)
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `10`

## Tenant Sync Hook Job

This chart includes an automated post-install/post-upgrade Helm hook Job (`tenantSync.enabled=true`) that synchronizes the seeded `m8flow_tenant` table row in PostgreSQL with Keycloak's generated Organization UUID to ensure seamless OAuth authentication.

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of pod replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `m8flow/m8flow-backend` |
| `image.tag` | Image tag (must match backend family) | `1.0.6-rc` |
| `image.pullPolicy` | Image pull policy | `Always` |
| `tenantSync.enabled` | Enable post-install tenant sync Helm hook Job | `true` |
| `masterAdminClientSync.enabled` | Enable master realm admin client sync Job | `true` |
| `backend.databaseUri` | PostgreSQL connection string | `""` (Required) |
| `backend.encryptionKey` | 32-character AES/Fernet raw encryption key | `""` (Required) |
| `backend.openIdClientId` | OIDC client ID | `"m8flow-backend"` |
| `backend.openIdClientSecretKey` | Keycloak client secret for backend | `""` (Required) |
| `backend.openIdServerUrl` | Keycloak realm URL | `""` (Required) |
| `backend.urlForFrontend` | Base URL of frontend | `""` (Required) |
| `flask.sessionSecretKey` | Flask session secret key | `""` (Required) |
| `nats.enabled` | Enable NATS event publishing | `true` |
| `nats.url` | NATS connection URL with credentials | `""` (Required) |
| `redis.host` | Redis service hostname | `"m8flow-redis"` |
| `minio.endpoint` | MinIO endpoint URL | `"http://m8flow-minio:9000"` |
| `processModels.persistence.enabled` | Enable persistence for process models | `true` |
| `processModels.persistence.existingClaim` | Existing PVC for process models | `"m8flow-demo-process-models"` |
| `templates.persistence.enabled` | Enable persistence for templates | `true` |
| `templates.persistence.existingClaim` | Existing PVC for templates | `"m8flow-demo-templates"` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.ingressClassName` | Ingress class name | `"alb"` |
| `ingress.hostname` | Domain hostname | `"demo.m8flow.ai"` |
| `ingress.path` | API ingress path pattern | `"/api/*"` |
