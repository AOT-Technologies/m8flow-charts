# m8flow Frontend

m8flow Frontend is a React single-page application (SPA) providing the user web interface for process modeling, task management, form filling, workflow execution, and platform administration.

## Introduction

This chart bootstraps a `m8flow-frontend` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-frontend`)
- `m8flow-backend` and `m8flow-iam` deployed first (for correct ingress ALB routing priority)

## Installing the Chart

1. Build chart dependencies:

```bash
helm dependency build charts/m8flow-frontend
```

2. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-frontend charts/m8flow-frontend -n demo --reuse-values \
  --set adminUiLinks.mcpServerUrl="https://demo.m8flow.ai/mcp" \
  --set adminUiLinks.celeryFlowerUrl="https://demo.m8flow.ai/flower/" \
  --set adminUiLinks.natsUiUrl="https://demo.m8flow.ai/nats-ui/" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="demo.m8flow.ai" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="100"
```

> **Note:** The frontend ingress rule order must be set to `100` (after backend `10` and iam `20`) so that specific paths (`/api/*`, `/realms/*`) are matched before the frontend catch-all `/*`.

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 200m
    memory: 512Mi
  requests:
    cpu: 500m
    memory: 1Gi
```

## Ingress & Route Configuration

- **Path**: `/*` (catch-all for SPA routes)
- **Port**: 80 (nginx container port 80)
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `100`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `m8flow/m8flow-frontend` |
| `image.tag` | Image tag | `1.0.6-rc` |
| `backendBaseUrl` | Base URL for backend API calls | `"/api/v1.0"` (Relative) |
| `adminUiLinks.mcpServerUrl` | Admin UI link to MCP server | `""` |
| `adminUiLinks.celeryFlowerUrl` | Admin UI link to Celery Flower | `""` |
| `adminUiLinks.natsUiUrl` | Admin UI link to NATS UI | `""` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.ingressClassName` | Ingress class name | `"alb"` |
| `ingress.hostname` | Hostname for frontend | `"demo.m8flow.ai"` |
