# m8flow IAM (Keycloak)

m8flow IAM provides identity management, single sign-on (SSO), realm authentication, multi-tenancy organization support, and RBAC authorization for m8flow. It deploys Keycloak 26 with custom m8flow realm extensions (`m8flow/m8flow-keycloak`).

## Introduction

This chart bootstraps a `m8flow-iam` StatefulSet deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart update (`helm dependency update charts/m8flow-iam`)
- External PostgreSQL Database (AWS RDS PostgreSQL with database `m8flow_keycloak` created)

> **Important:** Install `m8flow-iam` **before** backend-family charts (`m8flow-backend`, `m8flow-nats-consumer`, `m8flow-celery-worker`, `m8flow-celery-flower`, `m8flow-notification-worker`). Those charts auto-detect Keycloak's bootstrap admin credentials from `m8flow-iam`'s Kubernetes Secret.

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-iam
```

2. Retrieve database credentials:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-iam charts/m8flow-iam -n demo --reuse-values \
  --set externalDatabase.host="m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com" \
  --set-string externalDatabase.password="$RDS_PASSWORD" \
  --set ingress.hostname="demo.m8flow.ai" \
  --set ingressClassName=alb \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="20" \
  --set m8flowBackendUrl="https://demo.m8flow.ai" \
  --set m8flowBackendUrlForFrontend="https://demo.m8flow.ai"
```

## Admin Credentials Retrieval

Keycloak admin passwords are auto-generated and preserved across upgrades. Retrieve them via `kubectl`:

```bash
# Master Bootstrap Admin Password:
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' | base64 -d

# Master Super-Admin Password:
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_SUPER_ADMIN_PASSWORD}' | base64 -d
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 750m
    memory: 768Mi
  requests:
    cpu: 500m
    memory: 512Mi
```

## Ingress & Route Configuration

Exposed paths on the shared ALB (`m8flow-demo`, group order `20`):

- `/realms/*`
- `/admin/*`
- `/resources/*`
- `/robots.txt`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `m8flow/m8flow-keycloak` |
| `image.tag` | Image tag | `1.0.6-rc` |
| `httpEnabled` | Enable plain HTTP listener behind ALB | `true` |
| `externalDatabase.host` | PostgreSQL database host | `""` (Required) |
| `externalDatabase.port` | Database port | `5432` |
| `externalDatabase.user` | Database user | `"postgres"` |
| `externalDatabase.database` | Database name for Keycloak | `"m8flow_keycloak"` |
| `externalDatabase.password` | Database password | `""` (Required) |
| `m8flowBackendUrl` | Backend URL | `""` (Required) |
| `m8flowBackendUrlForFrontend` | Backend URL for frontend | `""` (Required) |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.hostname` | Keycloak domain hostname | `"demo.m8flow.ai"` |
