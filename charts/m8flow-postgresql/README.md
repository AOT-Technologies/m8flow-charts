# m8flow PostgreSQL

`m8flow-postgresql` is an optional in-cluster PostgreSQL database chart for local development or testing environments. 

> **Note:** In production and managed cloud environments (such as AWS EKS), this chart is **not used**. Instead, m8flow connects to an external managed database (e.g. AWS RDS PostgreSQL provisioned via `m8flow-deployment`).

## Introduction

This chart bootstraps an optional `m8flow-postgresql` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-postgresql`)

## Installing the Chart

To install the chart for local development:

```bash
helm dependency build charts/m8flow-postgresql
helm upgrade --install m8flow-postgresql charts/m8flow-postgresql -n dev --reuse-values \
  --set auth.username="postgres" \
  --set auth.password="your_secure_password" \
  --set auth.database="m8flow"
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 500m
    memory: 1Gi
  requests:
    cpu: 250m
    memory: 256Mi
```

## Persistence

- **Data Path**: `/var/lib/postgresql/data`
- **Volume Claim**: Dynamically provisioned PVC via `persistence.storageClass`.

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Container registry | `docker.io` |
| `image.repository` | Image repository | `postgres` |
| `image.tag` | Image tag | `"17"` |
| `auth.username` | PostgreSQL username | `"postgres"` |
| `auth.password` | PostgreSQL password | `"changeme_postgres_password"` |
| `auth.database` | Database name to create | `"m8flow"` |
| `service.ports.postgresql` | PostgreSQL service port | `5432` |
| `persistence.enabled` | Enable storage persistence | `true` |
