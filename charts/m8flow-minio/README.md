# m8flow-minio

![Version: 1.1.1](https://img.shields.io/badge/Version-1.1.1-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: RELEASE.2025-01-20T14-49-07Z](https://img.shields.io/badge/AppVersion-RELEASE.2025--01--20T14--49--07Z-informational?style=flat-square)

S3-compatible object storage for m8flow (process models, templates and attachments), running MinIO as a StatefulSet.

The image is `docker.io/m8flow/minio`, MinIO `RELEASE.2025-01-20T14-49-07Z` rebuilt from the upstream source tag. MinIO no longer publishes images or binaries, so `docker.io/minio/minio` cannot be pulled.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-minio oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-minio \
  --version 1.1.1 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-minio --version 1.1.1
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-minio --version 1.1.1
```

Upgrade or remove it:

```console
helm upgrade m8flow-minio oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-minio --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-minio -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-minio:1.1.1 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Requirements

Kubernetes: `>=1.25.0-0`

| Repository | Name | Version |
|------------|------|---------|
| file://../common | common | 1.0.2 |

## Prerequisites

- A PersistentVolumeClaim for the data, or a default StorageClass (`persistence.*`).
- The admin credentials (`auth.AdminUsername`, `auth.AdminPassword`). Pass them at install time from your secret store, never from a committed values file.

## Bucket initialisation

The `mcInitJob` hook runs on install and before every upgrade. It uses `mc` (`docker.io/m8flow/mc`) to create the `m8flow-process-models` and `m8flow-templates` buckets if they don't exist. It never deletes data.

## Sync jobs

Five optional hook Jobs copy data between MinIO and the cluster: `templateSync`, `processModelsSync`, `fetchUpstream`, `slackAttachments` and `smtpAttachments`. All are **disabled by default**. A Job cannot create its own PersistentVolumeClaim, so with `persistence.enabled=true` each one needs `persistence.existingClaim`; the chart fails with a clear message otherwise.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for pod assignment |
| args | list | `["server","/data","--console-address=:9001"]` | Override default container args (useful when using custom images) |
| auth.AdminPassword | string | `""` | MinIO root password. Set at install time from your secret store |
| auth.AdminUsername | string | `""` | MinIO root user. Set at install time from your secret store |
| automountServiceAccountToken | bool | `true` | Mount Service Account token in pod |
| autoscaling.behavior.scaleDown.policies | list | `[{"periodSeconds":300,"type":"Pods","value":1}]` | HPA scaling policies when scaling down e.g: Policy to scale one pod in 300s |
| autoscaling.behavior.scaleDown.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling down |
| autoscaling.behavior.scaleDown.stabilizationWindowSeconds | int | `300` | The number of seconds for which past recommendations should be considered while scaling down |
| autoscaling.behavior.scaleUp.policies | list | `[]` | HPA scaling policies when scaling up e.g: Policy to scale 20% of the pod in 60s |
| autoscaling.behavior.scaleUp.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling up |
| autoscaling.behavior.scaleUp.stabilizationWindowSeconds | int | `120` | The number of seconds for which past recommendations should be considered while scaling up |
| autoscaling.enabled | bool | `false` | Enable autoscaling for m8flow-minio |
| autoscaling.maxReplicas | int | `11` | Maximum number of m8flow-minio replicas |
| autoscaling.minReplicas | int | `1` | Minimum number of m8flow-minio replicas |
| autoscaling.targetCPU | string | `""` | Target CPU utilization percentage |
| autoscaling.targetMemory | string | `""` | Target Memory utilization percentage |
| command | list | `["minio"]` | Override default container command (useful when using custom images) |
| commonAnnotations | object | `{}` | Annotations to add to all deployed objects |
| commonLabels | object | `{}` | Labels to add to all deployed objects |
| containerPorts.http | int | `9000` | Container HTTP port |
| containerPorts.minio | int | `9001` | Container port of the MinIO console |
| containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Set container's Security Context allowPrivilegeEscalation |
| containerSecurityContext.capabilities.drop | list | `["ALL"]` | List of capabilities to be dropped |
| containerSecurityContext.enabled | bool | `false` | Enabled containers' Security Context |
| containerSecurityContext.privileged | bool | `false` | Set container's Security Context privileged |
| containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Set container's Security Context readOnlyRootFilesystem |
| containerSecurityContext.runAsGroup | int | `1001` | Set containers' Security Context runAsGroup |
| containerSecurityContext.runAsNonRoot | bool | `false` | Set container's Security Context runAsNonRoot |
| containerSecurityContext.runAsUser | int | `1001` | Set containers' Security Context runAsUser |
| containerSecurityContext.seLinuxOptions | object | `{}` | Set SELinux options in container |
| containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Set container's Security Context seccomp profile |
| customLivenessProbe | object | `{}` | Custom liveness probe |
| customReadinessProbe | object | `{}` | Custom readiness probe |
| customStartupProbe | object | `{}` | Custom startup probe |
| diagnosticMode.args | list | `["infinity"]` | Args to override all containers in the deployment |
| diagnosticMode.command | list | `["sleep"]` | Command to override all containers in the deployment |
| diagnosticMode.enabled | bool | `false` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) |
| existingSecret | string | `""` | Existing secret containing password,username,dbname and |
| extraEnvVars | list | `[]` | Extra environment variables to be set on formsflow api container |
| extraEnvVarsCM | string | `""` | Name of existing ConfigMap containing extra env vars |
| extraVolumeMounts | object | `{}` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) extraVolumeMounts: |
| extraVolumes | object | `{}` | Array to add extra volumes (evaluated as a template) extraVolumes: |
| fetchUpstream.args | list | `[]` | Override the container arguments |
| fetchUpstream.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| fetchUpstream.backoffLimit | int | `4` | Retries before the Job is marked failed |
| fetchUpstream.command | list | `[]` | Override the container command |
| fetchUpstream.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| fetchUpstream.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| fetchUpstream.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| fetchUpstream.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| fetchUpstream.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| fetchUpstream.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| fetchUpstream.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| fetchUpstream.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| fetchUpstream.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| fetchUpstream.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| fetchUpstream.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| fetchUpstream.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| fetchUpstream.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| fetchUpstream.enabled | bool | `false` | Run this Job |
| fetchUpstream.extraEnvVars | list | `[]` | Extra environment variables for the container |
| fetchUpstream.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| fetchUpstream.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| fetchUpstream.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| fetchUpstream.extraVolumes | list | `[]` | Extra volumes for the pods |
| fetchUpstream.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| fetchUpstream.image.pullPolicy | string | `"Always"` | Image pull policy |
| fetchUpstream.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| fetchUpstream.image.registry | string | `"docker.io"` | Image registry |
| fetchUpstream.image.repository | string | `"rclone/rclone"` | Image repository |
| fetchUpstream.image.tag | string | `"1.66.0"` | Image tag. Pin a released version; never `latest` |
| fetchUpstream.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| fetchUpstream.initContainers | list | `[]` | Extra init containers for the pods |
| fetchUpstream.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| fetchUpstream.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| fetchUpstream.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| fetchUpstream.persistence.enabled | bool | `false` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| fetchUpstream.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| fetchUpstream.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| fetchUpstream.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| fetchUpstream.persistence.size | string | `"2Gi"` | Size of the volume |
| fetchUpstream.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| fetchUpstream.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| fetchUpstream.podAnnotations | object | `{}` | Annotations for the pods |
| fetchUpstream.podLabels | object | `{}` | Extra labels for the pods |
| fetchUpstream.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| fetchUpstream.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| fetchUpstream.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| fetchUpstream.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| fetchUpstream.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| fetchUpstream.replicaCount | int | `1` | Number of pod replicas |
| fetchUpstream.resources | object | `{}` | Container resource requests and limits |
| fetchUpstream.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| fullnameOverride | string | `""` | String to fully override common.names.fullname |
| hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| image.pullPolicy | string | `"Always"` | Image pull policy |
| image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"m8flow/minio"` | Image repository |
| image.tag | string | `"RELEASE.2025-01-20T14-49-07Z"` | Image tag. Pin a released version; never `latest` |
| ingress.annotations | object | `{}` | Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. |
| ingress.apiVersion | string | `""` | Force Ingress API version (automatically detected if not set) |
| ingress.controller | string | `"default"` | The ingress controller type. Currently supports `default` and `gce` leave as `default` for most ingress controllers. |
| ingress.enabled | bool | `false` | Enable ingress record generation for m8flow-minio |
| ingress.extraHosts | list | `[]` | An array with additional hostname(s) to be covered with the ingress record e.g: extraHosts: |
| ingress.extraPaths | list | `[]` | Any additional arbitrary paths that may need to be added to the ingress under the main host. |
| ingress.extraRules | list | `[]` | Additional rules to be covered with this ingress record |
| ingress.extraTls | list | `[]` | The tls configuration for additional hostnames to be covered with this ingress record. |
| ingress.hostname | string | `"m8flow-minio.local"` | Default host for the ingress record (evaluated as template) |
| ingress.ingressClassName | string | `""` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) This is supported in Kubernetes 1.18+ and required if you have more than one IngressClass marked as the default for your cluster . |
| ingress.labels | object | `{}` | Additional labels for the Ingress resource. |
| ingress.path | string | `"/"` | Default path for the ingress record (evaluated as template) |
| ingress.pathType | string | `"ImplementationSpecific"` | Ingress path type |
| ingress.secrets | list | `[]` | If you're providing your own certificates, please use this to add the certificates as secrets key and certificate should start with -----BEGIN CERTIFICATE----- or |
| ingress.selfSigned | bool | `false` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm |
| ingress.servicePort | int | `9000` | Backend service port to use Default is http. Alternative is https. |
| ingress.tls | bool | `false` | Enable TLS configuration for the host defined at `ingress.hostname` parameter TLS certificates will be retrieved from a TLS secret with name: `{{- printf "%s-tls" (tpl .Values.ingress.hostname .) }}` You can: |
| lifecycleHooks | object | `{}` | for the m8flow-minio container(s) to automate configuration before or after startup |
| mcInitJob.args | list | `[]` | Override the container arguments |
| mcInitJob.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| mcInitJob.backoffLimit | int | `4` | Retries before the Job is marked failed |
| mcInitJob.command | list | `[]` | Override the container command |
| mcInitJob.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| mcInitJob.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| mcInitJob.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| mcInitJob.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| mcInitJob.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| mcInitJob.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| mcInitJob.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| mcInitJob.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| mcInitJob.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| mcInitJob.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| mcInitJob.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| mcInitJob.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| mcInitJob.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| mcInitJob.enabled | bool | `true` | Run this Job |
| mcInitJob.extraEnvVars | list | `[]` | Extra environment variables for the container |
| mcInitJob.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| mcInitJob.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| mcInitJob.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| mcInitJob.extraVolumes | list | `[]` | Extra volumes for the pods |
| mcInitJob.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| mcInitJob.image.pullPolicy | string | `"Always"` | Image pull policy |
| mcInitJob.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| mcInitJob.image.registry | string | `"docker.io"` | Image registry |
| mcInitJob.image.repository | string | `"m8flow/mc"` | Image repository |
| mcInitJob.image.tag | string | `"RELEASE.2025-02-21T16-00-46Z"` | Image tag. Pin a released version; never `latest` |
| mcInitJob.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| mcInitJob.initContainers | list | `[]` | Extra init containers for the pods |
| mcInitJob.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| mcInitJob.podAnnotations | object | `{}` | Annotations for the pods |
| mcInitJob.podLabels | object | `{}` | Extra labels for the pods |
| mcInitJob.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| mcInitJob.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| mcInitJob.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| mcInitJob.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| mcInitJob.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| mcInitJob.replicaCount | int | `1` | Number of pod replicas |
| mcInitJob.resources | object | `{}` | Container resource requests and limits |
| mcInitJob.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| nameOverride | string | `""` | String to partially override common.names.fullname |
| nodeAffinityPreset.key | string | `""` | Node label key to match. Ignored if `affinity` is set. |
| nodeAffinityPreset.type | string | `""` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| nodeAffinityPreset.values | list | `[]` | Node label values to match. Ignored if `affinity` is set. |
| nodeSelector | object | `{}` | Node labels for pod assignment |
| pdb.create | bool | `true` | If true, create a pod disruption budget for pods. |
| pdb.maxUnavailable | string | `""` | Maximum number / percentage of pods that may be made unavailable |
| pdb.minAvailable | string | `""` | Minimum number / percentage of pods that should remain scheduled |
| persistence.accessModes | list | `["ReadWriteOnce"]` | Persistent Volume Access Modes |
| persistence.annotations | object | `{}` | Persistent Volume Claim annotations |
| persistence.enabled | bool | `true` | Enable persistence on Redis&reg; If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. |
| persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| persistence.labels | object | `{}` | Persistent Volume Claim labels |
| persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| persistence.size | string | `"2Gi"` | Size of data volume |
| persistence.storageClass | string | `""` | Storage class of backing PVC If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is |
| persistence.subPath | string | `""` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services |
| podAffinityPreset | string | `""` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podAnnotations | object | `{}` | Pod annotations |
| podAntiAffinityPreset | string | `"soft"` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podLabels | object | `{}` | Extra labels for m8flow-minio pods |
| podSecurityContext.enabled | bool | `false` | Enabled m8flow-minio pods' Security Context |
| podSecurityContext.fsGroup | int | `1001` | Set m8flow-minio pod's Security Context fsGroup |
| podSecurityContext.fsGroupChangePolicy | string | `"Always"` | Set filesystem group change policy |
| podSecurityContext.supplementalGroups | list | `[]` | Set filesystem extra groups |
| podSecurityContext.sysctls | list | `[]` | Set kernel settings using the sysctl interface |
| priorityClassName | string | `""` | Pod priority |
| processModelsSync.args | list | `[]` | Override the container arguments |
| processModelsSync.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| processModelsSync.backoffLimit | int | `4` | Retries before the Job is marked failed |
| processModelsSync.command | list | `[]` | Override the container command |
| processModelsSync.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| processModelsSync.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| processModelsSync.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| processModelsSync.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| processModelsSync.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| processModelsSync.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| processModelsSync.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| processModelsSync.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| processModelsSync.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| processModelsSync.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| processModelsSync.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| processModelsSync.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| processModelsSync.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| processModelsSync.enabled | bool | `false` | Run this Job |
| processModelsSync.extraEnvVars | list | `[]` | Extra environment variables for the container |
| processModelsSync.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| processModelsSync.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| processModelsSync.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| processModelsSync.extraVolumes | list | `[]` | Extra volumes for the pods |
| processModelsSync.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| processModelsSync.image.pullPolicy | string | `"Always"` | Image pull policy |
| processModelsSync.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| processModelsSync.image.registry | string | `"docker.io"` | Image registry |
| processModelsSync.image.repository | string | `"rclone/rclone"` | Image repository |
| processModelsSync.image.tag | string | `"1.66.0"` | Image tag. Pin a released version; never `latest` |
| processModelsSync.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| processModelsSync.initContainers | list | `[]` | Extra init containers for the pods |
| processModelsSync.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| processModelsSync.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| processModelsSync.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| processModelsSync.persistence.enabled | bool | `true` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| processModelsSync.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| processModelsSync.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| processModelsSync.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| processModelsSync.persistence.size | string | `"2Gi"` | Size of the volume |
| processModelsSync.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| processModelsSync.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| processModelsSync.podAnnotations | object | `{}` | Annotations for the pods |
| processModelsSync.podLabels | object | `{}` | Extra labels for the pods |
| processModelsSync.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| processModelsSync.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| processModelsSync.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| processModelsSync.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| processModelsSync.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| processModelsSync.replicaCount | int | `1` | Number of pod replicas |
| processModelsSync.resources | object | `{}` | Container resource requests and limits |
| processModelsSync.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| replicaCount | int | `1` | Number of pod replicas |
| resources | object | `{"limits":{"cpu":"300m","memory":"1Gi"},"requests":{"cpu":"200m","memory":"512Mi"}}` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) |
| resourcesPreset | string | `"small"` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). |
| schedulerName | string | `""` | Name of the k8s scheduler (other than default) |
| service.annotations | object | `{}` | Annotations for m8flow-minio service |
| service.clusterIP | string | `""` | Static clusterIP or None for headless services |
| service.externalTrafficPolicy | string | `""` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer |
| service.headless.annotations | object | `{}` | Annotations for the headless service. |
| service.loadBalancerIP | string | `""` | loadBalancerIP if service type is `LoadBalancer` |
| service.loadBalancerSourceRanges | list | `[]` | Addresses that are allowed when service is LoadBalancer |
| service.ports | list | `[{"name":"http","port":9000,"protocol":"TCP","targetPort":9000},{"name":"minio","port":9001,"protocol":"TCP","targetPort":9001}]` | m8flow-minio service ports (evaluated as a template) |
| service.sessionAffinity | string | `"None"` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" If "ClientIP", consecutive client requests will be directed to the same Pod |
| service.sessionAffinityConfig | object | `{}` | Additional settings for the sessionAffinity sessionAffinityConfig: |
| service.type | string | `"ClusterIP"` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| sidecars | object | `{}` | Extra sidecar containers for the pods |
| slackAttachments.args | list | `[]` | Override the container arguments |
| slackAttachments.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| slackAttachments.backoffLimit | int | `4` | Retries before the Job is marked failed |
| slackAttachments.command | list | `[]` | Override the container command |
| slackAttachments.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| slackAttachments.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| slackAttachments.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| slackAttachments.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| slackAttachments.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| slackAttachments.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| slackAttachments.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| slackAttachments.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| slackAttachments.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| slackAttachments.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| slackAttachments.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| slackAttachments.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| slackAttachments.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| slackAttachments.enabled | bool | `false` | Run this Job |
| slackAttachments.extraEnvVars | list | `[]` | Extra environment variables for the container |
| slackAttachments.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| slackAttachments.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| slackAttachments.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| slackAttachments.extraVolumes | list | `[]` | Extra volumes for the pods |
| slackAttachments.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| slackAttachments.hostAttachments.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| slackAttachments.hostAttachments.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| slackAttachments.hostAttachments.persistence.enabled | bool | `false` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| slackAttachments.hostAttachments.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| slackAttachments.hostAttachments.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| slackAttachments.hostAttachments.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| slackAttachments.hostAttachments.persistence.size | string | `"2Gi"` | Size of the volume |
| slackAttachments.hostAttachments.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| slackAttachments.hostAttachments.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| slackAttachments.image.pullPolicy | string | `"Always"` | Image pull policy |
| slackAttachments.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| slackAttachments.image.registry | string | `"docker.io"` | Image registry |
| slackAttachments.image.repository | string | `"alpine"` | Image repository |
| slackAttachments.image.tag | string | `"3.20"` | Image tag. Pin a released version; never `latest` |
| slackAttachments.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| slackAttachments.initContainers | list | `[]` | Extra init containers for the pods |
| slackAttachments.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| slackAttachments.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| slackAttachments.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| slackAttachments.persistence.enabled | bool | `false` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| slackAttachments.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| slackAttachments.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| slackAttachments.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| slackAttachments.persistence.size | string | `"2Gi"` | Size of the volume |
| slackAttachments.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| slackAttachments.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| slackAttachments.podAnnotations | object | `{}` | Annotations for the pods |
| slackAttachments.podLabels | object | `{}` | Extra labels for the pods |
| slackAttachments.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| slackAttachments.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| slackAttachments.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| slackAttachments.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| slackAttachments.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| slackAttachments.replicaCount | int | `1` | Number of pod replicas |
| slackAttachments.resources | object | `{}` | Container resource requests and limits |
| slackAttachments.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| slackAttachments.userAccessDir | string | `"/app/data/email_attachments"` | Directory with attachments that users can access |
| smtpAttachments.args | list | `[]` | Override the container arguments |
| smtpAttachments.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| smtpAttachments.backoffLimit | int | `4` | Retries before the Job is marked failed |
| smtpAttachments.command | list | `[]` | Override the container command |
| smtpAttachments.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| smtpAttachments.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| smtpAttachments.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| smtpAttachments.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| smtpAttachments.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| smtpAttachments.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| smtpAttachments.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| smtpAttachments.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| smtpAttachments.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| smtpAttachments.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| smtpAttachments.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| smtpAttachments.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| smtpAttachments.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| smtpAttachments.enabled | bool | `false` | Run this Job |
| smtpAttachments.extraEnvVars | list | `[]` | Extra environment variables for the container |
| smtpAttachments.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| smtpAttachments.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| smtpAttachments.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| smtpAttachments.extraVolumes | list | `[]` | Extra volumes for the pods |
| smtpAttachments.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| smtpAttachments.hostAttachments.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| smtpAttachments.hostAttachments.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| smtpAttachments.hostAttachments.persistence.enabled | bool | `false` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| smtpAttachments.hostAttachments.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| smtpAttachments.hostAttachments.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| smtpAttachments.hostAttachments.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| smtpAttachments.hostAttachments.persistence.size | string | `"2Gi"` | Size of the volume |
| smtpAttachments.hostAttachments.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| smtpAttachments.hostAttachments.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| smtpAttachments.image.pullPolicy | string | `"Always"` | Image pull policy |
| smtpAttachments.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| smtpAttachments.image.registry | string | `"docker.io"` | Image registry |
| smtpAttachments.image.repository | string | `"alpine"` | Image repository |
| smtpAttachments.image.tag | string | `"3.20"` | Image tag. Pin a released version; never `latest` |
| smtpAttachments.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| smtpAttachments.initContainers | list | `[]` | Extra init containers for the pods |
| smtpAttachments.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| smtpAttachments.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| smtpAttachments.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| smtpAttachments.persistence.enabled | bool | `false` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| smtpAttachments.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| smtpAttachments.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| smtpAttachments.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| smtpAttachments.persistence.size | string | `"2Gi"` | Size of the volume |
| smtpAttachments.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| smtpAttachments.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| smtpAttachments.podAnnotations | object | `{}` | Annotations for the pods |
| smtpAttachments.podLabels | object | `{}` | Extra labels for the pods |
| smtpAttachments.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| smtpAttachments.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| smtpAttachments.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| smtpAttachments.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| smtpAttachments.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| smtpAttachments.replicaCount | int | `1` | Number of pod replicas |
| smtpAttachments.resources | object | `{}` | Container resource requests and limits |
| smtpAttachments.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| smtpAttachments.userAccessDir | string | `"/app/data/email_attachments"` | Directory with attachments that users can access |
| templateSync.args | list | `[]` | Override the container arguments |
| templateSync.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| templateSync.backoffLimit | int | `4` | Retries before the Job is marked failed |
| templateSync.command | list | `[]` | Override the container command |
| templateSync.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| templateSync.containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| templateSync.containerSecurityContext.customLivenessProbe | object | `{}` | Custom liveness probe. Replaces the default one |
| templateSync.containerSecurityContext.customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| templateSync.containerSecurityContext.customStartupProbe | object | `{}` | Custom startup probe. Replaces the default one |
| templateSync.containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| templateSync.containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| templateSync.containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| templateSync.containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| templateSync.containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| templateSync.containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| templateSync.containerSecurityContext.seLinuxOptions | object | `{}` | SELinux options for the container |
| templateSync.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| templateSync.enabled | bool | `false` | Run this Job |
| templateSync.extraEnvVars | list | `[]` | Extra environment variables for the container |
| templateSync.extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| templateSync.extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| templateSync.extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| templateSync.extraVolumes | list | `[]` | Extra volumes for the pods |
| templateSync.hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| templateSync.image.pullPolicy | string | `"Always"` | Image pull policy |
| templateSync.image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| templateSync.image.registry | string | `"docker.io"` | Image registry |
| templateSync.image.repository | string | `"rclone/rclone"` | Image repository |
| templateSync.image.tag | string | `"1.66.0"` | Image tag. Pin a released version; never `latest` |
| templateSync.imagePullSecrets | list | `[]` | Names of Secrets used to pull images from a private registry |
| templateSync.initContainers | list | `[]` | Extra init containers for the pods |
| templateSync.lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| templateSync.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| templateSync.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| templateSync.persistence.enabled | bool | `true` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| templateSync.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| templateSync.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| templateSync.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| templateSync.persistence.size | string | `"2Gi"` | Size of the volume |
| templateSync.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| templateSync.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| templateSync.podAnnotations | object | `{}` | Annotations for the pods |
| templateSync.podLabels | object | `{}` | Extra labels for the pods |
| templateSync.podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| templateSync.podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| templateSync.podSecurityContext.fsGroupChangePolicy | string | `"Always"` | When to change volume ownership to `fsGroup` |
| templateSync.podSecurityContext.supplementalGroups | list | `[]` | Extra group IDs for the pod |
| templateSync.podSecurityContext.sysctls | list | `[]` | Kernel parameters to set in the pod |
| templateSync.replicaCount | int | `1` | Number of pod replicas |
| templateSync.resources | object | `{}` | Container resource requests and limits |
| templateSync.resourcesPreset | string | `"small"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| terminationGracePeriodSeconds | string | `""` | In seconds, time the given to the m8flow-minio pod needs to terminate gracefully |
| tolerations | list | `[]` | Tolerations for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology Spread Constraints for pod assignment |
| updateStrategy.type | string | `"RollingUpdate"` | Set up update strategy for m8flow-minio installation. |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
