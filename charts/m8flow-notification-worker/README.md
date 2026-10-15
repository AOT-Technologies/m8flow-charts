# m8flow Notification Worker

Sends the notifications the m8flow backend publishes to NATS JetStream
(`m8flow.notifications.>`). It runs `m8flow-nats-consumer/notification_worker.py`
from the `m8flow-backend` image, inside the backend's Flask app, so it needs
the backend's settings, Secret and volumes.

Chart 2.x is for next-gen (`refactor/next-gen`). Environments on the 1.0.x app
keep the `m8flow-notification-worker-1.0.0` release.

## Prerequisites

- `m8flow-backend` installed in the namespace (its ConfigMap is loaded first)
- The Secret `m8flow-app-secrets` (from `m8flow-deployment/scripts/m8flow-app-secrets.py`),
  with `M8FLOW_NATS_URL`
- `m8flow-nats` running
- The shared EFS volumes (`m8flow-deployment/k8s/efs-shared-volumes.yaml`)
- A backend image that has `m8flow-nats-consumer/` (built after m8flow #245)

## Install

```bash
helm dependency build charts/m8flow-notification-worker
helm upgrade --install m8flow-notification-worker charts/m8flow-notification-worker -n dev \
  -f ../m8flow-deployment/k8s/helm-values/dev/m8flow-notification-worker.yaml
```

## Configuration

Environment variables come from three places, and for a key in more than one
the last wins:

1. `sharedConfigMap` (default `m8flow-backend`): the backend's settings,
   including `M8FLOW_NATS_ENABLED`. When it is not `true` the pod idles.
2. This chart's `config`: the stream it reads.
3. `existingSecret`: database and NATS URL.

| Parameter | Description | Default |
|---|---|---|
| `replicaCount` | Pods | `1` |
| `image.registry` | Image registry | `653405621825.dkr.ecr.us-east-2.amazonaws.com` |
| `image.repository` | Image repository | `m8flow-backend` |
| `image.tag` | Required. The same tag as `m8flow-backend` (one database and migration chain) | `""` |
| `image.pullPolicy` | Release tags are immutable | `IfNotPresent` |
| `sharedConfigMap` | ConfigMap loaded first | `m8flow-backend` |
| `existingSecret` | Required. The backend's Secret | `""` |
| `config.M8FLOW_NATS_NOTIFICATIONS_STREAM_NAME` | JetStream stream | `M8FLOW_NOTIFICATIONS` |
| `config.M8FLOW_NATS_NOTIFICATIONS_SUBJECT` | Subject filter | `m8flow.notifications.>` |
| `config.M8FLOW_NATS_NOTIFICATIONS_DURABLE_NAME` | Durable consumer | `m8flow-notification-worker` |
| `config.M8FLOW_NATS_FETCH_BATCH` | Messages per fetch | `10` |
| `config.M8FLOW_NATS_FETCH_TIMEOUT` | Fetch timeout, seconds | `5` |
| `processModels.persistence.existingClaim` | Required. The backend's process-models PVC | `""` |
| `processModels.persistence.subPath` | The same subPath as the backend | `""` |
| `templates.persistence.existingClaim` | Required. The backend's templates PVC | `""` |
| `templates.persistence.subPath` | The same subPath as the backend | `""` |
| `resources` | Requests and limits | 100m/512Mi, 200m/1Gi |
