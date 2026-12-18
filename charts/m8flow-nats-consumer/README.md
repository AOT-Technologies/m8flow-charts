# m8flow-nats-consumer

![Version: 2.0.3](https://img.shields.io/badge/Version-2.0.3-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

Starts m8flow process instances from events published to NATS JetStream (`m8flow.events.>`). It runs `m8flow-nats-consumer/trigger_event_consumer.py` from the `m8flow-backend` image, inside the backend's Flask app, so it needs the backend's settings, Secret and process-model volume.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-nats-consumer oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats-consumer \
  --version 2.0.3 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats-consumer --version 2.0.3
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats-consumer --version 2.0.3
```

Upgrade or remove it:

```console
helm upgrade m8flow-nats-consumer oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats-consumer --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-nats-consumer -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-nats-consumer:2.0.3 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Requirements

Kubernetes: `>=1.25.0-0`

| Repository | Name | Version |
|------------|------|---------|
| file://../common | common | 1.0.2 |

## Required values

The chart refuses to render until these are set:

| Value | Why |
|-------|-----|
| `image.tag` | A released m8flow-backend tag (X.Y.Z-rc), the same as m8flow-backend's |
| `existingSecret` | The same Secret as m8flow-backend's (created from AWS Secrets Manager) |

## Prerequisites

- `m8flow-backend` installed in the same namespace: this chart loads its ConfigMap first (`sharedConfigMap`).
- The Secret named in `existingSecret`, the same one the backend uses.
- The backend's process-models and templates PersistentVolumeClaims (`processModels.persistence.existingClaim`, `templates.persistence.existingClaim`), with the same `subPath` as the backend.
- `image.tag` set to the tag `m8flow-backend` runs. The workers import the backend's code and share its database and migration chain, so deploy them together.
- `m8flow-nats` running, and `M8FLOW_NATS_URL` and `M8FLOW_NATS_TOKEN_SALT` in the Secret.

## Configuration

Environment variables come from three places. For a key set in more than one, the last wins:

1. `sharedConfigMap` (default `m8flow-backend`): the backend's settings.
2. This chart's `config`: settings specific to this workload.
3. `existingSecret`: database, broker and other credentials.

When the backend's `M8FLOW_NATS_ENABLED` is not `true`, the pod idles.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for pod assignment |
| args | list | `[]` | Override default container args (useful when using custom images) |
| automountServiceAccountToken | bool | `true` | Mount Service Account token in pod |
| autoscaling.behavior.scaleDown.policies | list | `[{"periodSeconds":300,"type":"Pods","value":1}]` | HPA scaling policies when scaling down e.g: Policy to scale one pod in 300s |
| autoscaling.behavior.scaleDown.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling down |
| autoscaling.behavior.scaleDown.stabilizationWindowSeconds | int | `300` | The number of seconds for which past recommendations should be considered while scaling down |
| autoscaling.behavior.scaleUp.policies | list | `[]` | HPA scaling policies when scaling up e.g: Policy to scale 20% of the pod in 60s |
| autoscaling.behavior.scaleUp.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling up |
| autoscaling.behavior.scaleUp.stabilizationWindowSeconds | int | `120` | The number of seconds for which past recommendations should be considered while scaling up |
| autoscaling.enabled | bool | `false` | Enable autoscaling for m8flow-nats-consumer |
| autoscaling.maxReplicas | int | `11` | Maximum number of m8flow-nats-consumer replicas |
| autoscaling.minReplicas | int | `1` | Minimum number of m8flow-nats-consumer replicas |
| autoscaling.targetCPU | string | `""` | Target CPU utilization percentage |
| autoscaling.targetMemory | string | `""` | Target Memory utilization percentage |
| command | list | `["sh","-c","if [ \"$M8FLOW_NATS_ENABLED\" = \"true\" ]; then\n  PYTHONPATH=/app:/app/m8flow-backend/src \\\n  exec python m8flow-nats-consumer/trigger_event_consumer.py\nelse\n  echo \"M8FLOW_NATS_ENABLED is not true. Consumer idling.\"\n  exec tail -f /dev/null\nfi\n"]` | Override default container command (useful when using custom images) |
| commonAnnotations | object | `{}` | Annotations to add to all deployed objects |
| commonLabels | object | `{}` | Labels to add to all deployed objects |
| config | object | `{"M8FLOW_BACKEND_UPGRADE_DB":"false","M8FLOW_NATS_DEDUP_BUCKET":"m8flow-dedup","M8FLOW_NATS_DEDUP_TTL":"86400","M8FLOW_NATS_DURABLE_NAME":"m8flow-nats-consumer","M8FLOW_NATS_FETCH_BATCH":"10","M8FLOW_NATS_FETCH_TIMEOUT":"5","M8FLOW_NATS_STREAM_NAME":"m8flow-events","M8FLOW_NATS_SUBJECT":"m8flow.events.>"}` | This chart's own settings, rendered into its ConfigMap and loaded after sharedConfigMap, so they override it. |
| containerPorts.enabled | bool | `false` | Expose a container port. Off: the consumer serves no traffic |
| containerPorts.http | int | `8080` | Container HTTP port |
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
| existingSecret | string | `""` | Required. The same Secret as m8flow-backend's existingSecret (created from AWS Secrets Manager), loaded last. |
| extraEnvVars | list | `[{"name":"M8FLOW_BACKEND_USE_UV","value":"false"}]` | Extra environment variables to be set on formsflow documents-api container |
| extraEnvVarsCM | string | `""` | Name of existing ConfigMap containing extra env vars |
| extraVolumeMounts | list | `[]` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) extraVolumeMounts: |
| extraVolumes | list | `[]` | Array to add extra volumes (evaluated as a template) extraVolumes: |
| fullnameOverride | string | `""` | String to fully override common.names.fullname |
| hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"m8flow/m8flow-backend"` | Image repository |
| image.tag | string | `""` | Image tag. Pin a released version; never `latest` |
| ingress.annotations | object | `{}` | Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. |
| ingress.apiVersion | string | `""` | Force Ingress API version (automatically detected if not set) |
| ingress.controller | string | `"default"` | The ingress controller type. Currently supports `default` and `gce` leave as `default` for most ingress controllers. |
| ingress.enabled | bool | `false` | Enable ingress record generation for m8flow-nats-consumer |
| ingress.extraHosts | list | `[]` | An array with additional hostname(s) to be covered with the ingress record e.g: extraHosts: |
| ingress.extraPaths | list | `[]` | Any additional arbitrary paths that may need to be added to the ingress under the main host. |
| ingress.extraRules | list | `[]` | Additional rules to be covered with this ingress record |
| ingress.extraTls | list | `[]` | The tls configuration for additional hostnames to be covered with this ingress record. |
| ingress.hostname | string | `"m8flow-nats-consumer.local"` | Default host for the ingress record (evaluated as template) |
| ingress.ingressClassName | string | `""` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) This is supported in Kubernetes 1.18+ and required if you have more than one IngressClass marked as the default for your cluster . |
| ingress.labels | object | `{}` | Additional labels for the Ingress resource. |
| ingress.path | string | `"/"` | Default path for the ingress record (evaluated as template) |
| ingress.pathType | string | `"Prefix"` | Ingress path type |
| ingress.secrets | list | `[]` | If you're providing your own certificates, please use this to add the certificates as secrets key and certificate should start with -----BEGIN CERTIFICATE----- or |
| ingress.selfSigned | bool | `false` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm |
| ingress.servicePort | int | `5555` | Backend service port to use Default is http. Alternative is https. |
| ingress.tls | bool | `false` | Enable TLS configuration for the host defined at `ingress.hostname` parameter TLS certificates will be retrieved from a TLS secret with name: `{{- printf "%s-tls" (tpl .Values.ingress.hostname .) }}` You can: |
| lifecycleHooks | object | `{}` | for the m8flow-nats-consumer container(s) to automate configuration before or after startup |
| nameOverride | string | `""` | String to partially override common.names.fullname |
| nodeAffinityPreset.key | string | `""` | Node label key to match. Ignored if `affinity` is set. |
| nodeAffinityPreset.type | string | `""` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| nodeAffinityPreset.values | list | `[]` | Node label values to match. Ignored if `affinity` is set. |
| nodeSelector | object | `{}` | Node labels for pod assignment |
| pdb.create | bool | `true` | If true, create a pod disruption budget for pods. |
| pdb.maxUnavailable | string | `""` | Maximum number / percentage of pods that may be made unavailable |
| pdb.minAvailable | string | `""` | Minimum number / percentage of pods that should remain scheduled |
| podAffinityPreset | string | `""` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podAnnotations | object | `{}` | Pod annotations |
| podAntiAffinityPreset | string | `"soft"` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podLabels | object | `{}` | Extra labels for m8flow-nats-consumer pods |
| podSecurityContext.enabled | bool | `false` | Enabled m8flow-nats-consumer pods' Security Context |
| podSecurityContext.fsGroup | int | `1001` | Set m8flow-nats-consumer pod's Security Context fsGroup |
| podSecurityContext.fsGroupChangePolicy | string | `"Always"` | Set filesystem group change policy |
| podSecurityContext.supplementalGroups | list | `[]` | Set filesystem extra groups |
| podSecurityContext.sysctls | list | `[]` | Set kernel settings using the sysctl interface |
| priorityClassName | string | `""` | Pod priority |
| processModels.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| processModels.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| processModels.persistence.enabled | bool | `true` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| processModels.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| processModels.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| processModels.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| processModels.persistence.size | string | `"2Gi"` | Size of the volume |
| processModels.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| processModels.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| replicaCount | int | `1` | Number of pod replicas |
| resources | object | `{"limits":{"cpu":"200m","memory":"1Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) |
| resourcesPreset | string | `"small"` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). |
| schedulerName | string | `""` | Name of the k8s scheduler (other than default) |
| service.annotations | object | `{}` | Annotations for m8flow-nats-consumer service |
| service.clusterIP | string | `""` | Static clusterIP or None for headless services |
| service.enabled | bool | `false` | Create a Service. Off: the consumer serves no traffic |
| service.externalTrafficPolicy | string | `""` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer |
| service.headless.annotations | object | `{}` | Annotations for the headless service. |
| service.loadBalancerIP | string | `""` | loadBalancerIP if service type is `LoadBalancer` |
| service.loadBalancerSourceRanges | list | `[]` | Addresses that are allowed when service is LoadBalancer |
| service.ports | list | `[{"name":"http","port":5555,"protocol":"TCP","targetPort":"http"}]` | m8flow-nats-consumer service ports (evaluated as a template) |
| service.sessionAffinity | string | `"None"` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" If "ClientIP", consecutive client requests will be directed to the same Pod |
| service.sessionAffinityConfig | object | `{}` | Additional settings for the sessionAffinity sessionAffinityConfig: |
| service.type | string | `"ClusterIP"` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| sharedConfigMap | string | `"m8flow-backend"` | ConfigMap with the backend's settings (public URLs, Keycloak, broker, storage paths, M8FLOW_NATS_ENABLED), loaded first. The m8flow-backend release's own ConfigMap, so this can never drift from the API. |
| templates.persistence.accessModes | list | `["ReadWriteOnce"]` | Access modes of the volume |
| templates.persistence.annotations | object | `{}` | Annotations for the PersistentVolumeClaim |
| templates.persistence.enabled | bool | `true` | Mount a persistent volume. When false an emptyDir is used and data is lost with the pod |
| templates.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| templates.persistence.labels | object | `{}` | Labels for the PersistentVolumeClaim |
| templates.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| templates.persistence.size | string | `"2Gi"` | Size of the volume |
| templates.persistence.storageClass | string | `""` | StorageClass for a new claim. Empty uses the cluster default |
| templates.persistence.subPath | string | `""` | Sub-directory of the volume to mount |
| terminationGracePeriodSeconds | string | `""` | In seconds, time the given to the m8flow-nats-consumer pod needs to terminate gracefully |
| tolerations | list | `[]` | Tolerations for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology Spread Constraints for pod assignment |
| updateStrategy.rollingUpdate.maxSurge | string | `"25%"` | Pods that may be created above the desired count during a rolling update |
| updateStrategy.rollingUpdate.maxUnavailable | string | `"25%"` | Pods that may be unavailable during a rolling update |
| updateStrategy.type | string | `"RollingUpdate"` | Set up update strategy for m8flow-nats-consumer installation. |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
