# m8flow Celery Worker

m8flow Celery Worker handles asynchronous background tasks, script tasks, and scheduled job processing for the m8flow platform. It reuses the core `m8flow-backend` image (`m8flow/m8flow-backend`) to execute Celery worker processes.

## Introduction

This chart bootstraps a `m8flow-celery-worker` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-celery-worker`)
- External PostgreSQL Database (`m8flow-postgres`)
- Redis (`m8flow-redis` chart)
- NATS (`m8flow-nats` chart)
- MinIO (`m8flow-minio` chart)
- Shared EFS persistent volumes applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Build/update chart dependencies:

```bash
helm dependency update charts/m8flow-celery-worker
```

2. Retrieve database and secret credentials from AWS Secrets Manager / Kubernetes secrets:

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
helm upgrade --install m8flow-celery-worker charts/m8flow-celery-worker -n demo --reuse-values \
  --set database.uri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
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

`m8flow-celery-worker` requires shared persistent storage to read BPMN process models and execute script tasks:

- **Process Models**: Mounted at `/app/process_models` (bound to static EFS PVC `m8flow-demo-process-models`).
- **Templates**: Mounted at `/app/templates` (bound to static EFS PVC `m8flow-demo-templates`).

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of worker replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository (shares backend image) | `m8flow/m8flow-backend` |
| `image.tag` | Image tag (must match backend family) | `1.0.6-rc` |
| `database.uri` | PostgreSQL connection URI | `""` (Required) |
| `backend.encryptionKey` | 32-character AES/Fernet raw encryption key | `""` (Required) |
| `flask.sessionSecretKey` | Flask session secret key | `""` (Required) |
| `nats.url` | NATS connection URL with credentials | `""` (Required) |
| `redis.host` | Redis service hostname | `"m8flow-redis"` |
| `redis.port` | Redis port | `6379` |
| `minio.endpoint` | MinIO endpoint URL | `"http://m8flow-minio:9000"` |
| `processModels.persistence.enabled` | Enable persistence for process models | `true` |
| `processModels.persistence.existingClaim` | Existing PVC for process models | `"m8flow-demo-process-models"` |
| `templates.persistence.enabled` | Enable persistence for templates | `true` |
| `templates.persistence.existingClaim` | Existing PVC for templates | `"m8flow-demo-templates"` |
