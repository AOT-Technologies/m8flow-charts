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
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `docker.io` |
| `image.repository` | Configuration parameter for `image.repository` | `postgres` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. | `17` |
| `image.pullSecrets` | Optionally specify an array of imagePullSecrets (secrets must be manually created in the namespace) | `[]` |
| `auth.username` | User Authentication | `postgres` |
| `auth.password` | User Authentication | `changeme_postgres_password` |
| `auth.database` | User Authentication | `m8flow` |
| `auth.existingSecret` | Existing secret containing password,username,dbname and | `""` |
| `nameOverride` | String to partially override common.names.fullname | `""` |
| `fullnameOverride` | String to fully override common.names.fullname | `""` |
| `commonLabels` | Labels to add to all deployed objects | `{}` |
| `commonAnnotations` | Annotations to add to all deployed objects | `{}` |
| `tolerations` | Tolerations for pod assignment | `[]` |
| `nodeSelector` | Node labels for pod assignment | `{}` |
| `affinity` | Affinity for pod assignment | `{}` |
| `priorityClassName` | Pod priority | `""` |
| `schedulerName` | Name of the k8s scheduler (other than default) | `""` |
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-postgresql pod needs to terminate gracefully | `""` |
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
| `podLabels` | Extra labels for m8flow-postgresql pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `livenessProbe.enabled` | Configuration parameter for `livenessProbe.enabled` | `true` |
| `livenessProbe.failureThreshold` | Configuration parameter for `livenessProbe.failureThreshold` | `5` |
| `livenessProbe.initialDelaySeconds` | Configuration parameter for `livenessProbe.initialDelaySeconds` | `30` |
| `livenessProbe.periodSeconds` | Configuration parameter for `livenessProbe.periodSeconds` | `10` |
| `livenessProbe.successThreshold` | Configuration parameter for `livenessProbe.successThreshold` | `1` |
| `livenessProbe.timeoutSeconds` | Configuration parameter for `livenessProbe.timeoutSeconds` | `5` |
| `readinessProbe.enabled` | Configuration parameter for `readinessProbe.enabled` | `true` |
| `readinessProbe.initialDelaySeconds` | Configuration parameter for `readinessProbe.initialDelaySeconds` | `15` |
| `readinessProbe.periodSeconds` | Configuration parameter for `readinessProbe.periodSeconds` | `10` |
| `readinessProbe.timeoutSeconds` | Configuration parameter for `readinessProbe.timeoutSeconds` | `5` |
| `podSecurityContext.enabled` | Enabled m8flow-postgresql pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-postgresql pod's Security Context fsGroup | `1001` |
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
| `lifecycleHooks` | For the m8flow-postgresql container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow api container | `[]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `sidecars` | Sidecars configuration | `{}` |
| `ExtraContainer` | Configuration parameter for `ExtraContainer` | `{}` |
| `existingSecret` | Configuration parameter for `existingSecret` | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-postgresql installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Configuration parameter for `updateStrategy.rollingUpdate.maxSurge` | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Configuration parameter for `updateStrategy.rollingUpdate.maxUnavailable` | `25%` |
| `pdb.create` | If true, create a pod disruption budget for pods. | `true` |
| `pdb.minAvailable` | Minimum number / percentage of pods that should remain scheduled | `""` |
| `pdb.maxUnavailable` | Maximum number / percentage of pods that may be made unavailable | `""` |
| `resourcesPreset` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). | `small` |
| `resources.limits.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `500m` |
| `resources.limits.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `1Gi` |
| `resources.requests.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `250m` |
| `resources.requests.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `512Mi` |
| `customStartupProbe` | Custom startup probe | `{}` |
| `customLivenessProbe` | Custom liveness probe | `{}` |
| `customReadinessProbe` | Custom readiness probe | `{}` |
| `service.type` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) | `ClusterIP` |
| `service.ports` | [array] service ports (evaluated as a template) | `[{name: postgresql, port: 5432, protocol: TCP, targetPort: postgresql}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `initdb.scripts` | Specify dictionary of scripts to be run at first boot e.g: scripts: my_init_script.sh: \| #!/bin/sh echo "Do something." | `{}` |
| `initdb.scriptsConfigMap` | NOTE: This will override `primary.initdb.scripts` | `""` |
| `containerPorts.postgresql` | Configuration parameter for `containerPorts.postgresql` | `5432` |
| `autoscaling.enabled` | Enable autoscaling | `false` |
| `autoscaling.minReplicas` | Minimum number of replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `persistence.enabled` | Enable persistence | `true` |
| `persistence.existingClaim` | Existing PVC (optional) | `""` |
| `persistence.subPath` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services | `""` |
| `persistence.storageClass` | Storage class of backing PVC | `""` |
| `persistence.annotations` | Persistent Volume Claim annotations | `{}` |
| `persistence.labels` | Persistent Volume Claim labels | `{}` |
| `persistence.accessModes` | Persistent Volume Access Modes | `[ReadWriteOnce]` |
| `persistence.size` | Size of data volume | `8Gi` |
| `persistence.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
