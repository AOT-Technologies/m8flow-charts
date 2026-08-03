# m8flow Redis

m8flow Redis provides in-cluster caching and acts as the Celery task broker for asynchronous job queuing across `m8flow-backend`, `m8flow-celery-worker`, and `m8flow-celery-flower`.

## Introduction

This chart bootstraps a `m8flow-redis` StatefulSet deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-redis`)

## Installing the Chart

1. Build chart dependencies:

```bash
helm dependency build charts/m8flow-redis
```

2. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-redis charts/m8flow-redis -n demo --reuse-values \
  --set persistence.storageClass=efs-demo
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 250m
    memory: 256Mi
  requests:
    cpu: 100m
    memory: 128Mi
```

## Persistence

- **Data Path**: `/data`
- **Dynamic EFS Volume**: Bound to dynamic StorageClass `efs-demo` (dedicated per-pod EFS volume).

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `redis` |
| `image.tag` | Image tag | `7.4-alpine` |
| `service.ports.redis` | Redis service port | `6379` |
| `persistence.enabled` | Enable storage persistence | `true` |
| `persistence.storageClass` | StorageClass for dynamic volume | `"efs-demo"` |
