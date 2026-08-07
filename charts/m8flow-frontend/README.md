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
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `docker.io` |
| `image.repository` | Configuration parameter for `image.repository` | `m8flow/m8flow-frontend` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. | `1.0.6-rc` |
| `image.pullSecrets` | Optionally specify an array of imagePullSecrets (secrets must be manually created in the namespace) | `[]` |
| `nameOverride` | String to partially override common.names.fullname | `""` |
| `fullnameOverride` | String to fully override common.names.fullname | `""` |
| `commonLabels` | Labels to add to all deployed objects | `{}` |
| `commonAnnotations` | Annotations to add to all deployed objects | `{}` |
| `nodeSelector` | Node labels for pod assignment | `{}` |
| `tolerations` | Tolerations for pod assignment | `[]` |
| `affinity` | Affinity for pod assignment | `{}` |
| `priorityClassName` | Pod priority | `""` |
| `schedulerName` | Name of the k8s scheduler (other than default) | `""` |
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-frontend pod needs to terminate gracefully | `""` |
| `topologySpreadConstraints` | Topology Spread Constraints for pod assignment | `[]` |
| `diagnosticMode.enabled` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) | `false` |
| `diagnosticMode.command` | Command to override all containers in the deployment | `[sleep]` |
| `diagnosticMode.args` | Args to override all containers in the deployment | `[infinity]` |
| `hostAliases` | Add deployment host aliases | `[]` |
| `serviceAccount.create` | Specifies whether a service account should be created | `true` |
| `serviceAccount.annotations` | Annotations to add to the service account | `{}` |
| `serviceAccount.name` | The name of the service account to use. If not set and create is true, a name is generated using the fullname template | `""` |
| `serviceAccount.automountServiceAccountToken` | Configuration parameter for `serviceAccount.automountServiceAccountToken` | `false` |
| `podAnnotations` | Pod annotations | `{}` |
| `podLabels` | Extra labels for m8flow-frontend pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-frontend pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-frontend pod's Security Context fsGroup | `1001` |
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
| `lifecycleHooks` | For the m8flow-frontend container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsfloe bpm container | `[]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `existingSecret` | Configuration parameter for `existingSecret` | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-frontend installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-frontend | `true` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `Prefix` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-frontend.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/` |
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
| `rbac.create` | Whether to create and use RBAC resources or not | `false` |
| `rbac.rules` | Custom RBAC rules | `[]` |
| `psp.create` | Whether to create a PodSecurityPolicy. WARNING: PodSecurityPolicy is deprecated in Kubernetes v1.21 or later, unavailable in v1.25 or later | `false` |
| `pdb.create` | If true, create a pod disruption budget for pods. | `true` |
| `pdb.minAvailable` | Minimum number / percentage of pods that should remain scheduled | `""` |
| `pdb.maxUnavailable` | Maximum number / percentage of pods that may be made unavailable | `""` |
| `resourcesPreset` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). | `small` |
| `resources.limits.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `500m` |
| `resources.limits.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `1Gi` |
| `resources.requests.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `250m` |
| `resources.requests.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `512Mi` |
| `customStartupProbe` | Custom startup probe for the Web component Custom startup probe for the Web component | `{}` |
| `customLivenessProbe` | Custom liveness probe for the Web component | `{}` |
| `customReadinessProbe` | Custom readiness probe for the Web component | `{}` |
| `service.type` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) | `ClusterIP` |
| `service.ports` | [array] m8flow-frontend service ports (evaluated as a template) | `[{name: http, port: 8080, protocol: TCP, targetPort: http}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-frontend service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `8080` |
| `sidecars` | Add additional sidecar containers to the m8flow-frontend pod | `{}` |
| `ExtraContainer` | Configuration parameter for `ExtraContainer` | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-frontend | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-frontend replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-frontend replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `appRoutingStrategy` | Configuration parameter for `appRoutingStrategy` | `path_based` |
| `backendBaseUrl` | Relative path, not an absolute URL: frontend and backend are served from the SAME domain via the shared ALB's path-based routing (/api/* -> backend, /* -> frontend), so this works for any domain with no per-environment override needed. The previous default hardcoded the old QA ECS environment's domain (https://qa.m8flow.ai/...), so a fresh install here would silently call QA's backend instead of its own, unless overridden. | `/api/v1.0` |
| `multiTenantOn` | Configuration parameter for `multiTenantOn` | `true` |
| `spiffWorkflowFrontendInternalPort` | Configuration parameter for `spiffWorkflowFrontendInternalPort` | `8080` |
| `adminUiLinks.natsUiUrl` | Browser-reachable URLs embedded in the super-admin UI so users can find and click through to these features from inside the app itself, instead of needing to be told the URL out-of-band. These MUST be wired here, on the frontend chart - not m8flow-backend. The frontend container's own entrypoint (m8flow_frontend_entrypoint.sh in the app repo) reads these exact env var names from its own pod's environment at container startup and injects them into window.spiffworkflowFrontendJsenv inside index.html; nothing on the backend side is ever consulted for these three values. (Wiring these onto m8flow-backend's env, as a previous pass did, silently does nothing - the backend never reads these vars at all.) Each is optional per the app's own convention: leaving one empty hides that UI section/page entirely rather than showing a broken link, so it's safe to leave unset for any feature not actually exposed in a given environment (e.g. natsUiUrl below, deliberately left empty - m8flow-nats-ui has no external ingress in this deployment, see operations guide §12). If BOTH the runtime env var here AND its VITE_-prefixed build-time equivalent are unset, the frontend image falls back to a baked-in dev default (celeryFlowerUrl defaults to "http://localhost:6850" - the exact cause of the "localhost refused to connect" bug when this block was missing entirely). | `""` |
| `adminUiLinks.mcpServerUrl` | Browser-reachable URLs embedded in the super-admin UI so users can find and click through to these features from inside the app itself, instead of needing to be told the URL out-of-band. These MUST be wired here, on the frontend chart - not m8flow-backend. The frontend container's own entrypoint (m8flow_frontend_entrypoint.sh in the app repo) reads these exact env var names from its own pod's environment at container startup and injects them into window.spiffworkflowFrontendJsenv inside index.html; nothing on the backend side is ever consulted for these three values. (Wiring these onto m8flow-backend's env, as a previous pass did, silently does nothing - the backend never reads these vars at all.) Each is optional per the app's own convention: leaving one empty hides that UI section/page entirely rather than showing a broken link, so it's safe to leave unset for any feature not actually exposed in a given environment (e.g. natsUiUrl below, deliberately left empty - m8flow-nats-ui has no external ingress in this deployment, see operations guide §12). If BOTH the runtime env var here AND its VITE_-prefixed build-time equivalent are unset, the frontend image falls back to a baked-in dev default (celeryFlowerUrl defaults to "http://localhost:6850" - the exact cause of the "localhost refused to connect" bug when this block was missing entirely). | `""` |
| `adminUiLinks.celeryFlowerUrl` | Browser-reachable URLs embedded in the super-admin UI so users can find and click through to these features from inside the app itself, instead of needing to be told the URL out-of-band. These MUST be wired here, on the frontend chart - not m8flow-backend. The frontend container's own entrypoint (m8flow_frontend_entrypoint.sh in the app repo) reads these exact env var names from its own pod's environment at container startup and injects them into window.spiffworkflowFrontendJsenv inside index.html; nothing on the backend side is ever consulted for these three values. (Wiring these onto m8flow-backend's env, as a previous pass did, silently does nothing - the backend never reads these vars at all.) Each is optional per the app's own convention: leaving one empty hides that UI section/page entirely rather than showing a broken link, so it's safe to leave unset for any feature not actually exposed in a given environment (e.g. natsUiUrl below, deliberately left empty - m8flow-nats-ui has no external ingress in this deployment, see operations guide §12). If BOTH the runtime env var here AND its VITE_-prefixed build-time equivalent are unset, the frontend image falls back to a baked-in dev default (celeryFlowerUrl defaults to "http://localhost:6850" - the exact cause of the "localhost refused to connect" bug when this block was missing entirely). | `""` |
