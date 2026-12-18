# m8flow-nats

![Version: 1.0.2](https://img.shields.io/badge/Version-1.0.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.10](https://img.shields.io/badge/AppVersion-2.10-informational?style=flat-square)

NATS with JetStream: the event and notification bus between m8flow services. The backend publishes events and notifications; `m8flow-nats-consumer` and `m8flow-notification-worker` consume them.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-nats oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats \
  --version 1.0.2 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats --version 1.0.2
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats --version 1.0.2
```

Upgrade or remove it:

```console
helm upgrade m8flow-nats oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-nats --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-nats -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-nats:1.0.2 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Requirements

Kubernetes: `>=1.25.0-0`

| Repository | Name | Version |
|------------|------|---------|
| file://../common | common | 1.0.2 |

## Prerequisites

- A pre-created PersistentVolumeClaim for JetStream storage when `persistence.enabled=true` (`persistence.existingClaim`).

## Credentials

Clients authenticate with the user and password in the release's Secret, or in `auth.existingSecret`. If you set neither, the chart generates a random password on first install and keeps it on later `helm upgrade`s by reading the existing Secret (Helm `lookup`).

`lookup` returns nothing when the chart is rendered without cluster access: `helm template`, `--dry-run`, and GitOps tools such as Argo CD. There the chart generates a **new** password on every render, which disconnects every client. Use `auth.existingSecret` for any environment managed that way.

## Ports

| Port | Purpose |
|------|---------|
| 4222 | Client connections |
| 8222 | HTTP monitoring (read by the designer's NATS page) |

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for pod assignment |
| args | list | `["-js","--store_dir=/data/nats","-m","8222","--user=$(M8FLOW_NATS_USER)","--pass=$(M8FLOW_NATS_PASSWORD)"]` | Override default container args (useful when using custom images) |
| auth.annotations | object | `{}` | Annotations for the credentials Secret |
| auth.existingSecret | string | `""` | Existing secret containing username/password keys M8FLOW_NATS_USER and M8FLOW_NATS_PASSWORD. When set, this chart will not create its own auth secret and will read credentials from this one instead. |
| auth.password | string | `""` | NATS password. If empty, a random password is generated on first install and preserved across upgrades. |
| auth.username | string | `""` | NATS username. Defaults to "m8flow" if not set. |
| automountServiceAccountToken | bool | `true` | Mount Service Account token in pod |
| autoscaling.behavior.scaleDown.policies | list | `[{"periodSeconds":300,"type":"Pods","value":1}]` | HPA scaling policies when scaling down e.g: Policy to scale one pod in 300s |
| autoscaling.behavior.scaleDown.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling down |
| autoscaling.behavior.scaleDown.stabilizationWindowSeconds | int | `300` | The number of seconds for which past recommendations should be considered while scaling down |
| autoscaling.behavior.scaleUp.policies | list | `[]` | HPA scaling policies when scaling up e.g: Policy to scale 20% of the pod in 60s |
| autoscaling.behavior.scaleUp.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling up |
| autoscaling.behavior.scaleUp.stabilizationWindowSeconds | int | `120` | The number of seconds for which past recommendations should be considered while scaling up |
| autoscaling.enabled | bool | `false` | Enable autoscaling for m8flow-nats |
| autoscaling.maxReplicas | int | `11` | Maximum number of m8flow-nats replicas |
| autoscaling.minReplicas | int | `1` | Minimum number of m8flow-nats replicas |
| autoscaling.targetCPU | string | `""` | Target CPU utilization percentage |
| autoscaling.targetMemory | string | `""` | Target Memory utilization percentage |
| command | list | `[]` | Override default container command (useful when using custom images) |
| commonAnnotations | object | `{}` | Annotations to add to all deployed objects |
| commonLabels | object | `{}` | Labels to add to all deployed objects |
| containerPorts.custom | int | `31311` | Extra container port |
| containerPorts.monitoring | int | `8222` | HTTP monitoring port |
| containerPorts.nats | int | `4222` | Client port |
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
| extraEnvVars | list | `[]` | Extra environment variables to be set on formsflow documents-api container |
| extraEnvVarsCM | string | `""` | Name of existing ConfigMap containing extra env vars |
| extraVolumeMounts | object | `{}` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) extraVolumeMounts: |
| extraVolumes | object | `{}` | Array to add extra volumes (evaluated as a template) extraVolumes: |
| fullnameOverride | string | `""` | String to fully override common.names.fullname |
| hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| image.pullPolicy | string | `"Always"` | Image pull policy |
| image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"nats"` | Image repository |
| image.tag | string | `"2.10-alpine"` | Image tag. Pin a released version; never `latest` |
| ingress.annotations | object | `{}` | Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. |
| ingress.apiVersion | string | `""` | Force Ingress API version (automatically detected if not set) |
| ingress.controller | string | `"default"` | The ingress controller type. Currently supports `default` and `gce` leave as `default` for most ingress controllers. |
| ingress.enabled | bool | `false` | Enable ingress record generation for m8flow-nats |
| ingress.extraHosts | list | `[]` | An array with additional hostname(s) to be covered with the ingress record e.g: extraHosts: |
| ingress.extraPaths | list | `[]` | Any additional arbitrary paths that may need to be added to the ingress under the main host. |
| ingress.extraRules | list | `[]` | Additional rules to be covered with this ingress record |
| ingress.extraTls | list | `[]` | The tls configuration for additional hostnames to be covered with this ingress record. |
| ingress.hostname | string | `"m8flow-nats.local"` | Default host for the ingress record (evaluated as template) |
| ingress.ingressClassName | string | `""` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) This is supported in Kubernetes 1.18+ and required if you have more than one IngressClass marked as the default for your cluster . |
| ingress.labels | object | `{}` | Additional labels for the Ingress resource. |
| ingress.path | string | `"/"` | Default path for the ingress record (evaluated as template) |
| ingress.pathType | string | `"ImplementationSpecific"` | Ingress path type |
| ingress.secrets | list | `[]` | If you're providing your own certificates, please use this to add the certificates as secrets key and certificate should start with -----BEGIN CERTIFICATE----- or |
| ingress.selfSigned | bool | `false` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm |
| ingress.servicePort | int | `4222` | Backend service port to use Default is http. Alternative is https. |
| ingress.tls | bool | `false` | Enable TLS configuration for the host defined at `ingress.hostname` parameter TLS certificates will be retrieved from a TLS secret with name: `{{- printf "%s-tls" (tpl .Values.ingress.hostname .) }}` You can: |
| lifecycleHooks | object | `{}` | for the m8flow-nats container(s) to automate configuration before or after startup |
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
| podLabels | object | `{}` | Extra labels for m8flow-nats pods |
| podSecurityContext.enabled | bool | `false` | Enabled m8flow-nats pods' Security Context |
| podSecurityContext.fsGroup | int | `1001` | Set m8flow-nats pod's Security Context fsGroup |
| podSecurityContext.fsGroupChangePolicy | string | `"Always"` | Set filesystem group change policy |
| podSecurityContext.supplementalGroups | list | `[]` | Set filesystem extra groups |
| podSecurityContext.sysctls | list | `[]` | Set kernel settings using the sysctl interface |
| priorityClassName | string | `""` | Pod priority |
| replicaCount | int | `1` | Number of pod replicas |
| resources | object | `{"limits":{"cpu":"200m","memory":"1Gi"},"requests":{"cpu":"100m","memory":"512Mi"}}` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) |
| resourcesPreset | string | `"small"` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). |
| schedulerName | string | `""` | Name of the k8s scheduler (other than default) |
| service.annotations | object | `{}` | Annotations for m8flow-nats service |
| service.clusterIP | string | `""` | Static clusterIP or None for headless services |
| service.externalTrafficPolicy | string | `""` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer |
| service.headless.annotations | object | `{}` | Annotations for the headless service. |
| service.loadBalancerIP | string | `""` | loadBalancerIP if service type is `LoadBalancer` |
| service.loadBalancerSourceRanges | list | `[]` | Addresses that are allowed when service is LoadBalancer |
| service.ports | list | `[{"name":"nats","port":4222,"protocol":"TCP","targetPort":4222},{"name":"monitoring","port":8222,"protocol":"TCP","targetPort":8222},{"name":"custom","port":31311,"protocol":"TCP","targetPort":31311}]` | m8flow-nats service ports (evaluated as a template) |
| service.sessionAffinity | string | `"None"` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" If "ClientIP", consecutive client requests will be directed to the same Pod |
| service.sessionAffinityConfig | object | `{}` | Additional settings for the sessionAffinity sessionAffinityConfig: |
| service.type | string | `"ClusterIP"` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| sidecars | object | `{}` | Extra sidecar containers for the pods |
| terminationGracePeriodSeconds | string | `""` | In seconds, time the given to the m8flow-nats pod needs to terminate gracefully |
| tolerations | list | `[]` | Tolerations for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology Spread Constraints for pod assignment |
| updateStrategy.rollingUpdate.maxSurge | string | `"25%"` | Pods that may be created above the desired count during a rolling update |
| updateStrategy.rollingUpdate.maxUnavailable | string | `"25%"` | Pods that may be unavailable during a rolling update |
| updateStrategy.type | string | `"RollingUpdate"` | Set up update strategy for m8flow-nats installation. |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
