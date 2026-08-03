# m8flow Connector Proxy

m8flow Connector Proxy provides external integration capabilities for the m8flow platform, handling email (SMTP), Slack, and outbound HTTP service task executions and attachment caching.

## Introduction

This chart bootstraps a `m8flow-connector-proxy` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `bitnami/common` library chart build (`helm dependency update charts/m8flow-connector-proxy`)
- Shared EFS persistent volume applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-connector-proxy
```

2. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-connector-proxy charts/m8flow-connector-proxy -n demo --reuse-values \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-smtp-attachments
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

## Persistence

`m8flow-connector-proxy` uses persistent storage to buffer and store email/Slack attachments:

- **Attachment Storage Path**: `/opt/app-root/src/smtp_attachments`
- **PVC**: Bound to static EFS PVC `m8flow-demo-smtp-attachments` via `persistence.existingClaim`.

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `m8flow/m8flow-connector-proxy` |
| `image.tag` | Image tag | `1.0.6-rc` |
| `image.pullPolicy` | Image pull policy | `Always` |
| `service.type` | Kubernetes service type | `ClusterIP` |
| `service.ports.http` | Service HTTP port | `8004` |
| `persistence.enabled` | Enable volume persistence | `true` |
| `persistence.existingClaim` | Existing PVC for SMTP attachments | `"m8flow-demo-smtp-attachments"` |
