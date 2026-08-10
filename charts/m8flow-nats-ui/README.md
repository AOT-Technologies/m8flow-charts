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
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `ghcr.io` |
| `image.repository` | Configuration parameter for `image.repository` | `nats-nui/nui` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. | `latest` |
| `image.pullSecrets` | Optionally specify an array of imagePullSecrets (secrets must be manually created in the namespace) | `[]` |
| `nameOverride` | String to partially override common.names.fullname | `""` |
| `fullnameOverride` | String to fully override common.names.fullname | `""` |
| `commonLabels` | Labels to add to all deployed objects | `{}` |
| `commonAnnotations` | Annotations to add to all deployed objects | `{}` |
| `tolerations` | Tolerations for pod assignment | `[]` |
| `nodeSelector` | Node labels for pod assignment | `{}` |
| `affinity` | Affinity for pod assignment | `{}` |
| `priorityClassName` | Pod priority | `""` |
| `schedulerName` | Name of the k8s scheduler (other than default) | `""` |
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-nats-ui pod needs to terminate gracefully | `""` |
| `topologySpreadConstraints` | Topology Spread Constraints for pod assignment | `[]` |
| `diagnosticMode.enabled` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) | `false` |
| `diagnosticMode.command` | Command to override all containers in the deployment | `[sleep]` |
| `diagnosticMode.args` | Args to override all containers in the deployment | `[infinity]` |
| `hostAliases` | Configuration parameter for `hostAliases` | `[]` |
| `serviceAccount.create` | Specifies whether a service account should be created | `true` |
| `serviceAccount.annotations` | Annotations to add to the service account | `{}` |
| `serviceAccount.name` | The name of the service account to use. If not set and create is true, a name is generated using the fullname template | `""` |
| `serviceAccount.automountServiceAccountToken` | Configuration parameter for `serviceAccount.automountServiceAccountToken` | `false` |
| `podAnnotations` | Pod annotations | `{}` |
| `podLabels` | Extra labels for m8flow-nats-ui pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-nats-ui pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-nats-ui pod's Security Context fsGroup | `1001` |
| `containerSecurityContext.enabled` | Enabled containers' Security Context | `false` |
| `containerSecurityContext.seLinuxOptions` | [object,nullable] Set SELinux options in container | `{}` |
| `containerSecurityContext.runAsUser` | Set containers' Security Context runAsUser | `1001` |
| `containerSecurityContext.runAsGroup` | Set containers' Security Context runAsGroup | `1001` |
| `containerSecurityContext.runAsNonRoot` | Set container's Security Context runAsNonRoot | `false` |
| `containerSecurityContext.privileged` | Set container's Security Context privileged | `false` |
| `containerSecurityContext.readOnlyRootFilesystem` | Set container's Security Context readOnlyRootFilesystem | `false` |
| `containerSecurityContext.allowPrivilegeEscalation` | Set container's Security Context allowPrivilegeEscalation | `false` |
| `containerSecurityContext.capabilities.drop` | List of capabilities to be dropped | `[ALL]` |
| `containerSecurityContext.seccompProfile.type` | Set container's Security Context seccomp profile | `RuntimeDefault` |
| `command` | Override default container command (useful when using custom images) | `[]` |
| `args` | Override default container args (useful when using custom images) | `[]` |
| `lifecycleHooks` | For the m8flow-nats-ui container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow api container | `[]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `sidecars` | Sidecars configuration | `{}` |
| `ExtraContainer.image.registry` | Nginx sidecar image - fronts nats-nui with HTTP basic auth (nats-nui has no built-in auth of its own, unlike m8flow-celery-flower's Flower app, which has a --basic-auth flag). Same image already used for the backend/celery-flower nginx sidecars in this repo. | `docker.io` |
| `ExtraContainer.image.repository` | Nginx sidecar image - fronts nats-nui with HTTP basic auth (nats-nui has no built-in auth of its own, unlike m8flow-celery-flower's Flower app, which has a --basic-auth flag). Same image already used for the backend/celery-flower nginx sidecars in this repo. | `nginxinc/nginx-unprivileged` |
| `ExtraContainer.image.pullPolicy` | Nginx sidecar image - fronts nats-nui with HTTP basic auth (nats-nui has no built-in auth of its own, unlike m8flow-celery-flower's Flower app, which has a --basic-auth flag). Same image already used for the backend/celery-flower nginx sidecars in this repo. | `Always` |
| `ExtraContainer.image.tag` | Nginx sidecar image - fronts nats-nui with HTTP basic auth (nats-nui has no built-in auth of its own, unlike m8flow-celery-flower's Flower app, which has a --basic-auth flag). Same image already used for the backend/celery-flower nginx sidecars in this repo. | `latest` |
| `htpasswdImage.registry` | Image used by the initContainer that generates the | `docker.io` |
| `htpasswdImage.repository` | Image used by the initContainer that generates the | `httpd` |
| `htpasswdImage.pullPolicy` | Image used by the initContainer that generates the | `Always` |
| `htpasswdImage.tag` | Image used by the initContainer that generates the | `2.4-alpine` |
| `auth.username` | Basic auth username | `admin` |
| `auth.password` | Basic auth password - auto-generated and preserved | `""` |
| `existingSecret` | Configuration parameter for `existingSecret` | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-nats-ui installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-nats-ui | `true` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `ImplementationSpecific` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-nats-ui.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/nats-ui/*` |
| `ingress.servicePort` | Backend service port to use | `8080` |
| `ingress.annotations` | [object] Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. | `{}` |
| `ingress.labels` | Additional labels for the Ingress resource. | `{}` |
| `ingress.tls` | Enable TLS configuration for the host defined at `ingress.hostname` parameter | `false` |
| `ingress.selfSigned` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm | `false` |
| `ingress.extraHosts` | An array with additional hostname(s) to be covered with the ingress record | `[]` |
| `ingress.extraPaths` | Any additional arbitrary paths that may need to be added to the ingress under the main host. | `[]` |
| `ingress.extraTls` | The tls configuration for additional hostnames to be covered with this ingress record. | `[]` |
| `ingress.secrets` | If you're providing your own certificates, please use this to add the certificates as secrets | `[]` |
| `ingress.extraRules` | Additional rules to be covered with this ingress record | `[]` |
| `pdb.create` | If true, create a pod disruption budget for pods. | `true` |
| `pdb.minAvailable` | Minimum number / percentage of pods that should remain scheduled | `""` |
| `pdb.maxUnavailable` | Maximum number / percentage of pods that may be made unavailable | `""` |
| `resourcesPreset` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). | `small` |
| `resources.limits.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `300m` |
| `resources.limits.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `1Gi` |
| `resources.requests.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `200m` |
| `resources.requests.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `512Mi` |
| `customStartupProbe` | Custom startup probe for the Web component Custom startup probe for the Web component | `{}` |
| `customLivenessProbe` | Custom liveness probe for the Web component | `{}` |
| `customReadinessProbe` | Custom readiness probe for the Web component | `{}` |
| `service.type` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) | `ClusterIP` |
| `service.ports` | [array] m8flow-nats-ui service ports (evaluated as a template) | `[{name: http, port: 31311, protocol: TCP, targetPort: http}, {name: proxy, port: 8080,     protocol: TCP, targetPort: proxy}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-nats-ui service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `31311` |
| `containerPorts.proxy` | Configuration parameter for `containerPorts.proxy` | `8080` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-nats-ui | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-nats-ui replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-nats-ui replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `persistence.enabled` | Enable persistence on Redis&reg; | `true` |
| `persistence.existingClaim` | Existing PVC (optional) | `""` |
| `persistence.subPath` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services | `""` |
| `persistence.storageClass` | Storage class of backing PVC | `""` |
| `persistence.annotations` | Persistent Volume Claim annotations | `{}` |
| `persistence.labels` | Persistent Volume Claim labels | `{}` |
| `persistence.accessModes` | Persistent Volume Access Modes | `[ReadWriteOnce]` |
| `persistence.size` | Size of data volume | `2Gi` |
| `persistence.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
