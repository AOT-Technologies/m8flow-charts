# m8flow NATS Consumer

Starts m8flow process instances from events published to NATS JetStream
(`m8flow.events.>`). It runs `m8flow-nats-consumer/trigger_event_consumer.py`
from the `m8flow-backend` image, inside the backend's Flask app, so it needs
the backend's settings, Secret and process-model volume.

Chart 2.x is for next-gen (`refactor/next-gen`). Environments on the 1.0.x app
keep the `m8flow-nats-consumer-1.0.0` release.

## Prerequisites

- `m8flow-backend` installed in the namespace (its ConfigMap is loaded first)
- The Secret `m8flow-app-secrets` (from `m8flow-deployment/scripts/m8flow-app-secrets.py`),
  with `M8FLOW_NATS_URL` and `M8FLOW_NATS_TOKEN_SALT`
- `m8flow-nats` running
- The shared EFS volumes (`m8flow-deployment/k8s/efs-shared-volumes.yaml`)
- A backend image that has `m8flow-nats-consumer/` (built after m8flow #245)

## Install

```bash
helm dependency build charts/m8flow-nats-consumer
helm upgrade --install m8flow-nats-consumer charts/m8flow-nats-consumer -n dev \
  -f ../m8flow-deployment/k8s/helm-values/dev/m8flow-nats-consumer.yaml
```

## Configuration

Environment variables come from three places, and for a key in more than one
the last wins:

1. `sharedConfigMap` (default `m8flow-backend`): the backend's settings,
   including `M8FLOW_NATS_ENABLED`. When it is not `true` the pod idles.
2. This chart's `config`: the stream it reads.
3. `existingSecret`: database, NATS URL and token salt.

| Parameter | Description | Default |
|---|---|---|
| `replicaCount` | Pods | `1` |
| `image.registry` | Image registry | `653405621825.dkr.ecr.us-east-2.amazonaws.com` |
| `image.repository` | Image repository | `m8flow-backend` |
| `image.tag` | Required. The same tag as `m8flow-backend` (one database and migration chain) | `""` |
| `image.pullPolicy` | Release tags are immutable | `IfNotPresent` |
| `sharedConfigMap` | ConfigMap loaded first | `m8flow-backend` |
| `existingSecret` | Required. The backend's Secret | `""` |
| `config.M8FLOW_NATS_STREAM_NAME` | JetStream stream | `m8flow-events` |
| `config.M8FLOW_NATS_SUBJECT` | Subject filter | `m8flow.events.>` |
| `config.M8FLOW_NATS_DURABLE_NAME` | Durable consumer | `m8flow-nats-consumer` |
| `config.M8FLOW_NATS_FETCH_BATCH` | Messages per fetch | `10` |
| `config.M8FLOW_NATS_FETCH_TIMEOUT` | Fetch timeout, seconds | `5` |
| `config.M8FLOW_NATS_DEDUP_BUCKET` | KV bucket for duplicate events | `m8flow-dedup` |
| `config.M8FLOW_NATS_DEDUP_TTL` | How long an event id is remembered, seconds | `86400` |
| `processModels.persistence.existingClaim` | Required. The backend's process-models PVC | `""` |
| `processModels.persistence.subPath` | The same subPath as the backend | `""` |
| `templates.persistence.existingClaim` | Required. The backend's templates PVC | `""` |
| `templates.persistence.subPath` | The same subPath as the backend | `""` |
| `resources` | Requests and limits | 100m/512Mi, 200m/1Gi |
