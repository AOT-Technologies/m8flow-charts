# m8flow Jira MCP Server

m8flow Jira MCP is a third-party Model Context Protocol (MCP) server (`ghcr.io/sooperset/mcp-atlassian`) that exposes Jira Cloud capabilities as MCP tools over HTTP for m8flow's AI-agent and workflow automation tooling.

## Introduction

This chart bootstraps a `m8flow-jira-mcp` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart update (`helm dependency update charts/m8flow-jira-mcp`)
- Atlassian Jira Cloud instance credentials (Jira URL, User email, API token)

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-jira-mcp
```

2. Fetch Jira API token (e.g., from AWS SSM Parameter Store):

```bash
JIRA_API_TOKEN=$(aws ssm get-parameter --region us-east-2 \
  --name /m8flow/qa/jira/api-token --with-decryption \
  --query 'Parameter.Value' --output text)
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-jira-mcp charts/m8flow-jira-mcp -n demo --reuse-values \
  --set jira.url="https://aottech.atlassian.net" \
  --set jira.username="your-jira-email@example.com" \
  --set jira.apiToken="$JIRA_API_TOKEN"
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

## Internal Architecture & Ingress

By default, `ingress.enabled=false`. This component is an internal cluster service called directly by in-cluster AI-agent services on port `8000` (`GET /healthz` for health checks).

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `ghcr.io` |
| `image.repository` | Third-party image (sooperset/mcp-atlassian), not m8flow's own code - confirmed from the QA ECS reference deployment (m8flow-qa-jira-mcp:6). | `sooperset/mcp-atlassian` |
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
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-jira-mcp pod needs to terminate gracefully | `""` |
| `topologySpreadConstraints` | Topology Spread Constraints for pod assignment | `[]` |
| `diagnosticMode.enabled` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) | `false` |
| `diagnosticMode.command` | Command to override all containers in the deployment | `[sleep]` |
| `diagnosticMode.args` | Args to override all containers in the deployment | `[infinity]` |
| `livenessProbe.enabled` | Enable livenessProbe | `true` |
| `livenessProbe.initialDelaySeconds` | Initial delay seconds for livenessProbe | `60` |
| `livenessProbe.periodSeconds` | Period seconds for livenessProbe | `15` |
| `livenessProbe.timeoutSeconds` | Timeout seconds for livenessProbe | `5` |
| `livenessProbe.failureThreshold` | Failure threshold for livenessProbe | `5` |
| `livenessProbe.successThreshold` | Success threshold for livenessProbe | `1` |
| `readinessProbe.enabled` | Enable readinessProbe | `true` |
| `readinessProbe.initialDelaySeconds` | Initial delay seconds for readinessProbe | `15` |
| `readinessProbe.periodSeconds` | Period seconds for readinessProbe | `15` |
| `readinessProbe.timeoutSeconds` | Timeout seconds for readinessProbe | `5` |
| `readinessProbe.failureThreshold` | Failure threshold for readinessProbe | `5` |
| `readinessProbe.successThreshold` | Success threshold for readinessProbe | `1` |
| `hostAliases` | Configuration parameter for `hostAliases` | `[]` |
| `serviceAccount.create` | Specifies whether a service account should be created | `true` |
| `serviceAccount.annotations` | Annotations to add to the service account | `{}` |
| `serviceAccount.name` | The name of the service account to use. If not set and create is true, a name is generated using the fullname template | `""` |
| `serviceAccount.automountServiceAccountToken` | Configuration parameter for `serviceAccount.automountServiceAccountToken` | `false` |
| `podAnnotations` | Pod annotations | `{}` |
| `podLabels` | Extra labels for m8flow-jira-mcp pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-jira-mcp pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-jira-mcp pod's Security Context fsGroup | `1001` |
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
| `args` | Override default container args (useful when using custom images) | `[--transport, streamable-http, --stateless, --port, '8000', -vv]` |
| `lifecycleHooks` | For the m8flow-jira-mcp container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow api container | `[]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `sidecars` | Sidecars configuration | `{}` |
| `ExtraContainer` | Configuration parameter for `ExtraContainer` | `{}` |
| `existingSecret` | Nginx configuration for sidecar | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-jira-mcp installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-jira-mcp | `false` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `ImplementationSpecific` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-jira-mcp.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/jira-mcp/*` |
| `ingress.servicePort` | Backend service port to use | `8000` |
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
| `service.ports` | [array] m8flow-jira-mcp service ports (evaluated as a template) | `[{name: http, port: 8000, protocol: TCP, targetPort: http}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-jira-mcp service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `8000` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-jira-mcp | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-jira-mcp replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-jira-mcp replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `persistence.enabled` | Enable persistence on Redis&reg; | `false` |
| `persistence.existingClaim` | Existing PVC (optional) | `""` |
| `persistence.subPath` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services | `""` |
| `persistence.storageClass` | Storage class of backing PVC | `""` |
| `persistence.annotations` | Persistent Volume Claim annotations | `{}` |
| `persistence.labels` | Persistent Volume Claim labels | `{}` |
| `persistence.accessModes` | Persistent Volume Access Modes | `[ReadWriteOnce]` |
| `persistence.size` | Size of data volume | `2Gi` |
| `selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
| `jira.host` | M8flow-jira-mcp application configuration | `0.0.0.0` |
| `jira.port` | M8flow-jira-mcp application configuration | `8000` |
| `jira.transport` | M8flow-jira-mcp application configuration | `streamable-http` |
| `jira.loggingStdout` | M8flow-jira-mcp application configuration | `true` |
| `jira.url` | Base URL of the Jira instance this server talks to | `""` |
| `jira.username` | Jira account username (email) used for API auth | `""` |
| `jira.sslVerify` | Verify TLS certs on requests to jira.url - only disable for self-signed/internal Jira instances | `true` |
| `jira.apiToken` | Jira API token for jira.username - required, no sensible default (credential). | `""` |
