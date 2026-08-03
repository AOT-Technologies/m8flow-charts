# m8flow n8n Workflow Automation

m8flow n8n deploys the [n8n.io](https://n8n.io) workflow automation engine (`docker.n8n.io/n8nio/n8n:2.29.8`) alongside m8flow for building complex integrations, webhooks, and multi-service automation workflows.

## Introduction

This chart bootstraps an `n8n` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-n8n`)
- Shared EFS volume applied (`k8s/efs-shared-volumes.yaml`) for persistent storage
- Wildcard ACM SSL Certificate for `*.demo.m8flow.ai`

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-n8n
```

2. Deploy or upgrade the chart:

```bash
export DOMAIN="demo.m8flow.ai"
export N8N_CERT_ARN="arn:aws:acm:ca-central-1:653405621825:certificate/11f9ec24-d3e7-44a8-a88e-779e0747b9b6"

helm upgrade --install m8flow-n8n charts/m8flow-n8n -n demo --reuse-values \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-n8n-data \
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

> **Note:** `m8flow-n8n` runs on its own dedicated AWS ALB using a wildcard ACM certificate (`*.demo.m8flow.ai`). Do not pass `group.name` so that a dedicated ALB is provisioned.

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 1000m
    memory: 1Gi
  requests:
    cpu: 250m
    memory: 512Mi
```

## Persistence

- **Mount Path**: `/home/node/.n8n`
- **Volume**: Bound to static EFS PVC `m8flow-demo-n8n-data` (Access point `demo-n8n-data`).

## Ingress & Route Configuration

- **Domain**: `n8n.demo.m8flow.ai`
- **Port**: 5678
- **Dedicated ALB**: Provisioned independently of shared ALB.

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Container registry | `docker.n8n.io` |
| `image.repository` | Image repository | `n8nio/n8n` |
| `image.tag` | Image tag | `2.29.8` |
| `n8n.host` | External hostname | `"n8n.demo.m8flow.ai"` |
| `n8n.protocol` | Protocol scheme | `"https"` |
| `n8n.webhookUrl` | External base webhook URL | `"https://n8n.demo.m8flow.ai/"` |
| `n8n.proxyHops` | Trust ALB proxy hops | `"1"` |
| `persistence.enabled` | Enable storage persistence | `true` |
| `persistence.existingClaim` | Existing PVC for n8n data | `"m8flow-demo-n8n-data"` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.hostname` | Dedicated domain hostname | `"n8n.demo.m8flow.ai"` |
