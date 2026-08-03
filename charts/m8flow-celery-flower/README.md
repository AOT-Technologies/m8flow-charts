# m8flow Celery Flower

m8flow Celery Flower provides real-time web-based monitoring and administration for Celery workers and background task queues in the m8flow platform. It reuses the core `m8flow-backend` image (`m8flow/m8flow-backend`) to run Celery Flower.

## Introduction

This chart bootstraps a `m8flow-celery-flower` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-celery-flower`)
- Shared PostgreSQL database (`m8flow-postgres`)
- Shared Redis instance (`m8flow-redis`)
- `m8flow-iam` (Keycloak) installed in the same namespace

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-celery-flower
```

2. Retrieve required database passwords and shared secret keys from AWS Secrets Manager / Kubernetes secrets:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-celery-flower charts/m8flow-celery-flower -n demo --reuse-values \
  --set database.uri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="demo.m8flow.ai" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="30"
```

## Basic Authentication Credential

Basic HTTP authentication is enabled on Flower. Retrieve the auto-generated password via:

```bash
kubectl get secret m8flow-celery-flower -n demo -o jsonpath='{.data.M8FLOW_BACKEND_CELERY_FLOWER_BASIC_AUTH}' | base64 -d
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 500m
    memory: 1Gi
  requests:
    cpu: 100m
    memory: 256Mi
```

## Ingress & Route Configuration

When ingress is enabled, Flower is routed under `/flower/`:

- **Path**: `/flower/*`
- **Port**: 5555 (via nginx sidecar on port 8000)
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `30`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of pod replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository (shares backend image) | `m8flow/m8flow-backend` |
| `image.tag` | Image tag (must match backend family) | `1.0.6-rc` |
| `database.uri` | PostgreSQL connection URI | `""` (Required) |
| `backend.encryptionKey` | 32-character AES/Fernet raw encryption key | `""` (Required) |
| `flask.sessionSecretKey` | Flask session secret key | `""` (Required) |
| `redis.host` | Redis service hostname | `"m8flow-redis"` |
| `redis.port` | Redis port | `6379` |
| `celery.flower.urlPrefix` | Celery Flower URL path prefix | `"flower"` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.ingressClassName` | Ingress class name | `"alb"` |
| `ingress.hostname` | Hostname for Flower | `"demo.m8flow.ai"` |
