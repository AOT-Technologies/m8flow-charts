# m8flow MCP Server Service

m8flow MCP Server Service is a standalone Model Context Protocol (MCP) server (`docker.io/m8flow/mcp-server`) that exposes m8flow's backend API endpoints as structured MCP tools over HTTP, enabling AI agents and external clients to interact with m8flow processes.

## Introduction

This chart bootstraps a `m8flow-mcp-server-service` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart update (`helm dependency update charts/m8flow-mcp-server-service`)
- Running `m8flow-backend` and `m8flow-iam` (Keycloak) releases

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-mcp-server-service
```

2. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-mcp-server-service charts/m8flow-mcp-server-service -n demo --reuse-values \
  --set mcp.keycloak.clientSecret="$OIDC_CLIENT_SECRET" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="demo.m8flow.ai" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="40" \
  --set mcp.oidc.baseUrl="https://demo.m8flow.ai/mcp" \
  --set mcp.oidc.issuerUrl="https://demo.m8flow.ai/realms/m8flow"
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 500m
    memory: 512Mi
  requests:
    cpu: 100m
    memory: 128Mi
```

## Ingress & Route Configuration

Exposed on the shared ALB under path `/mcp/*`:

- **Path**: `/mcp/*`
- **Port**: 8001
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `40`
- **Health Check**: `GET /mcp/health` or `GET /health`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `m8flow/mcp-server` |
| `image.tag` | Image tag | `1.0.6-rc` |
| `mcp.m8flowApiUrl` | Backend API URL | `"http://m8flow-backend:8000"` |
| `mcp.keycloak.clientSecret` | OIDC client secret for authentication | `""` (Required) |
| `mcp.oidc.baseUrl` | Public MCP URL | `"https://demo.m8flow.ai/mcp"` |
| `mcp.oidc.issuerUrl` | Keycloak realm issuer URL | `"https://demo.m8flow.ai/realms/m8flow"` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.hostname` | Ingress domain hostname | `"demo.m8flow.ai"` |
| `ingress.path` | Ingress route path | `"/mcp/*"` |
