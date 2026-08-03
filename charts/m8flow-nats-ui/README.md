# m8flow NATS UI

m8flow NATS UI provides a web-based monitoring dashboard (`nats-nui/nui`) for inspecting NATS message streams, JetStream topics, consumers, and connections. It includes a protective nginx sidecar providing HTTP basic authentication and WebSocket proxying.

## Introduction

This chart bootstraps a `m8flow-nats-ui` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-nats-ui`)
- Running `m8flow-nats` broker instance
- Shared EFS persistent volume applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Build chart dependencies:

```bash
helm dependency build charts/m8flow-nats-ui
```

2. Deploy or upgrade the chart:

```bash
export DOMAIN="demo.m8flow.ai"
export CERT_ARN="arn:aws:acm:ca-central-1:653405621825:certificate/cd080fef-15cf-489c-b3bb-ae13e470f5e3"
export ALB_GROUP="m8flow-demo"

helm upgrade --install m8flow-nats-ui charts/m8flow-nats-ui -n demo --reuse-values \
  --set persistence.enabled=true \
  --set persistence.existingClaim=m8flow-demo-nats-ui-data \
  --set-string auth.username="admin" \
  --set-string auth.password="" \
  --set-string htpasswdImage.registry="docker.io" --set-string htpasswdImage.repository="httpd" --set-string htpasswdImage.tag="2.4-alpine" --set-string htpasswdImage.pullPolicy="Always" \
  --set-string ExtraContainer.image.registry="docker.io" --set-string ExtraContainer.image.repository="nginxinc/nginx-unprivileged" --set-string ExtraContainer.image.tag="latest" --set-string ExtraContainer.image.pullPolicy="Always" \
  --set containerPorts.http=31311 --set containerPorts.proxy=8080 \
  --set service.ports[0].name=http --set service.ports[0].port=31311 --set-string service.ports[0].targetPort=http --set service.ports[0].protocol=TCP \
  --set service.ports[1].name=proxy --set service.ports[1].port=8080 --set-string service.ports[1].targetPort=proxy --set service.ports[1].protocol=TCP \
  --set-string ingress.servicePort="proxy" \
  --set-string ingress.path="/nats-ui/*" \
  --set-string ingress.pathType="ImplementationSpecific" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="$DOMAIN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="$ALB_GROUP" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="50"
```

## Basic Authentication Credential

Retrieve the auto-generated basic-auth password via `kubectl`:

```bash
kubectl get secret m8flow-nats-ui -n demo -o jsonpath='{.data.NATS_UI_BASIC_AUTH_PASSWORD}' | base64 -d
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

- **Mount Path**: `/db` (BadgerDB database holding saved connections)
- **PVC**: Bound to static EFS PVC `m8flow-demo-nats-ui-data`.

## Ingress & Route Configuration

- **Path**: `/nats-ui/*`
- **Port**: 8080 (via nginx basic-auth proxy)
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `50`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Docker registry | `docker.io` |
| `image.repository` | Image repository | `natsnui/nui` |
| `image.tag` | Image tag | `v0.8.0` |
| `auth.username` | Basic auth username | `"admin"` |
| `auth.password` | Basic auth password | `""` (Auto-generated) |
| `persistence.enabled` | Enable persistence for saved connections | `true` |
| `persistence.existingClaim` | Existing PVC for NATS UI database | `"m8flow-demo-nats-ui-data"` |
| `ingress.enabled` | Enable Ingress resource | `true` |
| `ingress.hostname` | Domain hostname | `"demo.m8flow.ai"` |
| `ingress.path` | Ingress path pattern | `"/nats-ui/*"` |
