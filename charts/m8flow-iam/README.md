# m8flow-iam

![Version: 1.1.5](https://img.shields.io/badge/Version-1.1.5-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

Keycloak 26 with the m8flow theme and realm configuration: single sign-on, multi-tenant organisations and role-based access for m8flow. It runs as a StatefulSet and stores its data in an external PostgreSQL database.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-iam oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-iam \
  --version 1.1.5 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-iam --version 1.1.5
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-iam --version 1.1.5
```

Upgrade or remove it:

```console
helm upgrade m8flow-iam oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-iam --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-iam -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-iam:1.1.5 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Requirements

Kubernetes: `>=1.25.0-0`

| Repository | Name | Version |
|------------|------|---------|
| file://../common | common | 1.0.2 |

## Required values

The chart refuses to render until these are set. With `auth.existingSecret`, only `image.tag` is required: the Secret supplies the database connection instead (see [Credentials](#credentials)).

| Value | Why |
|-------|-----|
| `image.tag` | A released m8flow-keycloak tag (X.Y.Z-rc) |
| `externalDatabase.host` | Your RDS endpoint |
| `externalDatabase.user` | Non-root username for Keycloak |
| `externalDatabase.password` | Password for the non-root username for Keycloak |

## Prerequisites

- A PostgreSQL database and login for Keycloak, reachable from the cluster.
- For any environment you keep, a Secret with Keycloak's credentials, named in `auth.existingSecret` (see [Credentials](#credentials)).
- An ingress controller. The defaults target the AWS Load Balancer Controller (`ingressClassName: alb`).
- `image.tag` set to a released `m8flow-keycloak` tag. The image carries the m8flow realm, theme and providers.

## Credentials

Recommended: create the Secret yourself and set `auth.existingSecret` and `extraEnvVarsSecret` to its name. The chart then creates no Secret, and the database values above are not needed. The Secret must hold:

| Key | Value |
|-----|-------|
| `KC_DB` | `postgres` |
| `KC_DB_URL` | `jdbc:postgresql://<host>:<port>/<database>` |
| `KC_DB_USERNAME`, `KC_DB_PASSWORD` | Keycloak's database login |
| `KEYCLOAK_ADMIN`, `KEYCLOAK_ADMIN_PASSWORD` | Master realm admin |
| `KC_BOOTSTRAP_ADMIN_USERNAME`, `KC_BOOTSTRAP_ADMIN_PASSWORD` | The same admin, under Keycloak 26's names |
| `KEYCLOAK_SUPER_ADMIN_USER`, `KEYCLOAK_SUPER_ADMIN_PASSWORD` | m8flow's platform super-admin |
| `M8FLOW_KEYCLOAK_SPOKE_CLIENT_SECRET`, `M8FLOW_KEYCLOAK_MASTER_CLIENT_SECRET` | Secret of the `m8flow-backend` client; the backend's Secret holds the same value |
| `MINIO_ENDPOINT` | Not secret; for example `http://m8flow-minio:9000` |

Without `auth.existingSecret` the chart stores Keycloak's bootstrap admin and m8flow super-admin passwords in the release's Secret. If you don't set them, the chart generates random ones on first install and keeps them on later `helm upgrade`s by reading the existing Secret (Helm `lookup`).

`lookup` returns nothing when the chart is rendered without cluster access: `helm template`, `--dry-run`, and GitOps tools such as Argo CD. There the chart generates **new** passwords on every render. Set the passwords explicitly for any environment managed that way.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for pod assignment |
| apiVersions | list | `[]` | Override Kubernetes API versions reported by .Capabilities |
| args | list | `["start","--import-realm"]` | Override default container args (useful when using custom images) Required: the custom m8flow-keycloak image's entrypoint script forwards its own "$@" straight to `kc.sh "$@"` - with no args at all (this chart's previous default), kc.sh just prints usage and never actually starts the server, and the container hangs "Running" but never becomes usable. |
| auth.adminPassword | string | `""` | Keycloak administrator password for the new user |
| auth.adminUser | string | `"Admin"` | Keycloak administrator user |
| auth.superAdminPassword | string | `""` | Password for that account. If left empty, the entrypoint script (docker/keycloak-entrypoint.sh in the m8flow repo) falls back to the literal string "super-admin" for BOTH username and password when KEYCLOAK_SUPER_ADMIN_USER/_PASSWORD are unset - a real, live weak-credential risk if you don't set this. |
| auth.superAdminUser | string | `""` | Username for the permanent super-admin account the custom entrypoint creates in the master realm. |
| automountServiceAccountToken | bool | `true` | Mount Service Account token in Keycloak pods |
| autoscaling.hpa.behavior.scaleDown.policies | list | `[{"periodSeconds":300,"type":"Pods","value":1}]` | HPA scaling policies when scaling down e.g: Policy to scale one pod in 300s |
| autoscaling.hpa.behavior.scaleDown.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling down |
| autoscaling.hpa.behavior.scaleDown.stabilizationWindowSeconds | int | `300` | The number of seconds for which past recommendations should be considered while scaling down |
| autoscaling.hpa.behavior.scaleUp.policies | list | `[]` | HPA scaling policies when scaling up e.g: Policy to scale 20% of the pod in 60s |
| autoscaling.hpa.behavior.scaleUp.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling up |
| autoscaling.hpa.behavior.scaleUp.stabilizationWindowSeconds | int | `120` | The number of seconds for which past recommendations should be considered while scaling up |
| autoscaling.hpa.enabled | bool | `false` | Enable HPA for Keycloak pods |
| autoscaling.hpa.maxReplicas | int | `11` | Maximum number of Keycloak replicas |
| autoscaling.hpa.minReplicas | int | `1` | Minimum number of Keycloak replicas |
| autoscaling.hpa.targetCPU | string | `""` | Target CPU utilization percentage |
| autoscaling.hpa.targetMemory | string | `""` | Target Memory utilization percentage |
| autoscaling.vpa.annotations | object | `{}` | Annotations for VPA resource |
| autoscaling.vpa.controlledResources | list | `[]` | VPA List of resources that the vertical pod autoscaler can control. Defaults to cpu and memory |
| autoscaling.vpa.enabled | bool | `false` | Enable VPA for Keycloak pods |
| autoscaling.vpa.maxAllowed | object | `{}` | VPA Max allowed resources for the pod |
| autoscaling.vpa.minAllowed | object | `{}` | VPA Min allowed resources for the pod |
| autoscaling.vpa.updatePolicy.updateMode | string | `"Auto"` | Autoscaling update policy Specifies whether recommended updates are applied when a Pod is started and whether recommended updates are applied during the life of a Pod Possible values are "Off", "Initial", "Recreate", and "Auto". |
| clusterDomain | string | `"cluster.local"` | Default Kubernetes cluster domain |
| command | list | `[]` | Override default container command (useful when using custom images) |
| commonAnnotations | object | `{}` | Annotations to add to all deployed objects |
| commonLabels | object | `{}` | Labels to add to all deployed objects |
| containerPorts.http | int | `8080` | Keycloak HTTP container port |
| containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Set container's Security Context allowPrivilegeEscalation |
| containerSecurityContext.capabilities.drop | list | `["ALL"]` | List of capabilities to be dropped |
| containerSecurityContext.enabled | bool | `true` | Enabled containers' Security Context |
| containerSecurityContext.privileged | bool | `false` | Set container's Security Context privileged |
| containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Set container's Security Context readOnlyRootFilesystem |
| containerSecurityContext.runAsGroup | int | `1000` | Set containers' Security Context runAsGroup |
| containerSecurityContext.runAsNonRoot | bool | `true` | Set container's Security Context runAsNonRoot |
| containerSecurityContext.runAsUser | int | `1000` | Set containers' Security Context runAsUser |
| containerSecurityContext.seLinuxOptions | object | `{}` | Set SELinux options in container |
| containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Set container's Security Context seccomp profile |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Set allowPrivilegeEscalation in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.capabilities.drop | list | `["ALL"]` | List of capabilities to be dropped in "prepare-write-dirs" init-containers |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.enabled | bool | `true` | Enabled "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.privileged | bool | `false` | Set privileged in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.readOnlyRootFilesystem | bool | `true` | Set readOnlyRootFilesystem in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsGroup | int | `1001` | Set runAsGroup in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsNonRoot | bool | `true` | Set runAsNonRoot in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsUser | int | `1001` | Set runAsUser in "prepare-write-dirs" init-containers' Security Context |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.seLinuxOptions | object | `{}` | Set SELinux options in "prepare-write-dirs" init-containers |
| defaultInitContainers.prepareWriteDirs.containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Set seccomp profile in "prepare-write-dirs" init-containers |
| defaultInitContainers.prepareWriteDirs.enabled | bool | `false` | Enable init container that copies writable directories to an empty dir Disabled: this chart's template calls a "keycloak.defaultInitContainers.prepareWriteDirs" helper that was never defined (a leftover reference to Bitnami's own Keycloak chart, which this one was originally copied from) and its emptyDir mounts target /opt/bitnami/keycloak/* paths that don't exist in this custom image anyway (see readOnlyRootFilesystem note above). |
| defaultInitContainers.prepareWriteDirs.resources | object | `{}` | Set Keycloak "prepare-write-dirs" init container requests and limits for different resources like CPU or memory (essential for production workloads) E.g: resources: |
| defaultInitContainers.prepareWriteDirs.resourcesPreset | string | `"nano"` | Set Keycloak "prepare-write-dirs" init container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if defaultInitContainers.prepareWriteDirs.resources is set (defaultInitContainers.prepareWriteDirs.resources is recommended for production). |
| diagnosticMode.args | list | `["infinity"]` | Args to override all containers in the chart release |
| diagnosticMode.command | list | `["sleep"]` | Command to override all containers in the chart release |
| diagnosticMode.enabled | bool | `false` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) |
| dnsConfig | object | `{}` | DNS Configuration pod |
| dnsPolicy | string | `""` | DNS Policy for pod |
| enableServiceLinks | bool | `true` | If set to false, disable Kubernetes service links in the pod spec |
| externalDatabase.database | string | `"m8flow_keycloak"` | Keycloak database name |
| externalDatabase.existingSecret | string | `""` | Name of an existing secret resource containing the database credentials |
| externalDatabase.existingSecretPasswordKey | string | `""` | Name of an existing secret key containing the database credentials |
| externalDatabase.existingSecretUserKey | string | `""` | Name of an existing secret key containing the database user |
| externalDatabase.host | string | `""` | Database host |
| externalDatabase.password | string | `""` | Password for the non-root username for Keycloak |
| externalDatabase.port | int | `5432` | Database port number |
| externalDatabase.schema | string | `"public"` | Keycloak database schema |
| externalDatabase.user | string | `"postgres"` | Non-root username for Keycloak |
| extraContainerPorts | list | `[]` | Optionally specify extra list of additional ports for Keycloak container e.g: extraContainerPorts: |
| extraDeploy | list | `[]` | Array of extra objects to deploy with the release |
| extraEnvVars | list | `[]` | Extra environment variables to be set on Keycloak container |
| extraEnvVarsCM | string | `""` | Name of existing ConfigMap containing extra env vars |
| extraEnvVarsSecret | string | `""` | Name of existing Secret containing extra env vars |
| extraStartupArgs | string | `""` | Extra default startup args |
| extraVolumeMounts | list | `[]` | Optionally specify extra list of additional volumeMounts for Keycloak container(s) |
| extraVolumes | list | `[]` | Optionally specify extra list of additional volumes for Keycloak pods |
| fullnameOverride | string | `""` | String to fully override common.names.fullname |
| global.compatibility.omitEmptySeLinuxOptions | bool | `false` | If set to true, removes the seLinuxOptions from the securityContexts when it is set to an empty object |
| global.compatibility.openshift.adaptSecurityContext | string | `"auto"` | Adapt the securityContext sections of the deployment to make them compatible with Openshift restricted-v2 SCC: remove runAsUser, runAsGroup and fsGroup and let the platform use their allowed default IDs. Possible values: auto (apply if the detected running cluster is Openshift), force (perform the adaptation always), disabled (do not perform adaptation) |
| global.defaultStorageClass | string | `""` | Global default StorageClass for Persistent Volume(s) |
| global.imagePullSecrets | list | `[]` | Global Docker registry secret names as an array |
| global.imageRegistry | string | `""` | Global Docker Image registry |
| global.security.allowInsecureImages | bool | `false` | Allows skipping image verification |
| hostAliases | list | `[]` | Deployment pod host aliases |
| hostnameStrict | bool | `true` | Disables dynamically resolving the hostname from request headers (ignored if ingress.enabled is false). |
| httpEnabled | bool | `true` | Force enabling HTTP endpoint (by default is only enabled if TLS is disabled) |
| httpRelativePath | string | `"/"` | Set the path relative to '/' for serving resources |
| image.debug | bool | `false` | Enable Keycloak image debug mode |
| image.digest | string | `""` | Keycloak image digest in the way sha256:aa.... Please note this parameter, if set, will override the tag |
| image.pullPolicy | string | `"IfNotPresent"` | Keycloak image pull policy |
| image.pullSecrets | list | `[]` | Keycloak image pull secrets |
| image.registry | string | `"docker.io"` | [default: REGISTRY_NAME] Keycloak image registry |
| image.repository | string | `"m8flow/m8flow-keycloak"` | [default: REPOSITORY_NAME/keycloak] Keycloak image repository |
| image.tag | string | `""` | Image tag. Pin a released version; never `latest` |
| ingress.annotations | object | `{}` | Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. |
| ingress.apiVersion | string | `""` | Force Ingress API version (automatically detected if not set) |
| ingress.controller | string | `"default"` | The ingress controller type. Currently supports `default` and `gce` leave as `default` for most ingress controllers. |
| ingress.enabled | bool | `true` | Enable ingress record generation for Keycloak Required for real browser-based login: the browser must be redirected to Keycloak's own authorization endpoint directly, so it needs a URL reachable from outside the cluster, not just the internal ClusterIP Service. Without this, SPIFFWORKFLOW_BACKEND_AUTH_CONFIGS__0__uri has nothing valid to point at and login fails with a 500 |
| ingress.extraHosts | list | `[]` | An array with additional hostname(s) to be covered with the ingress record e.g: extraHosts: |
| ingress.extraPaths | list | `[{"backend":{"service":{"name":"m8flow-iam","port":{"name":"http"}}},"path":"/resources/*","pathType":"ImplementationSpecific"},{"backend":{"service":{"name":"m8flow-iam","port":{"name":"http"}}},"path":"/admin/*","pathType":"ImplementationSpecific"},{"backend":{"service":{"name":"m8flow-iam","port":{"name":"http"}}},"path":"/robots.txt","pathType":"ImplementationSpecific"}]` | Any additional arbitrary paths that may need to be added to the ingress under the main host. |
| ingress.extraRules | list | `[]` | Additional rules to be covered with this ingress record |
| ingress.extraTls | list | `[]` | The tls configuration for additional hostnames to be covered with this ingress record. |
| ingress.hostname | string | `"keycloak.local"` | Default host for the ingress record (evaluated as template) |
| ingress.ingressClassName | string | `""` | IngressClass that will be be used to implement the Ingress (evaluated as template) Required if you have more than one IngressClass marked as the default for your cluster |
| ingress.labels | object | `{}` | Additional labels for the Ingress resource. |
| ingress.path | string | `"/realms/*"` | Default path for the ingress record With pathType: ImplementationSpecific (this chart's default), AWS's ALB controller treats this as a literal path pattern with no implicit wildcard (same class of bug already fixed on m8flow-backend's own ingress.path - see operations guide §6) - needs an explicit /* to match anything under /realms, not just the literal path "/realms". |
| ingress.pathType | string | `"ImplementationSpecific"` | Ingress path type |
| ingress.secrets | list | `[]` | If you're providing your own certificates, please use this to add the certificates as secrets key and certificate should start with -----BEGIN CERTIFICATE----- or |
| ingress.selfSigned | bool | `false` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm |
| ingress.servicePort | string | `"http"` | Backend service port to use Default is http. Alternative is https. |
| ingress.tls | bool | `false` | Enable TLS configuration for the host defined at `ingress.hostname` parameter TLS certificates will be retrieved from a TLS secret with name: `{{- printf "%s-tls" (tpl .Values.ingress.hostname .) }}` You can: |
| initContainers | list | `[]` | Add additional init containers to the Keycloak pods |
| initdbScripts | object | `{}` | Dictionary of initdb scripts Specify dictionary of scripts to be run at first boot |
| initdbScriptsConfigMap | string | `""` | ConfigMap with the initdb scripts (Note: Overrides `initdbScripts`) |
| keycloakRealm | string | `"m8flow"` | Name of the m8flow realm |
| kubeVersion | string | `""` | Override Kubernetes version reported by .Capabilities |
| lifecycleHooks | object | `{}` | LifecycleHooks to set additional configuration at startup |
| m8flowBackendUrl | string | `""` | Backend URL Keycloak calls from inside the cluster |
| m8flowBackendUrlForFrontend | string | `""` | Backend URL used in links that reach the browser |
| minReadySeconds | int | `0` | How many seconds a pod needs to be ready before killing the next, during update |
| minio.annotations | object | `{}` | Annotations for the MinIO settings Secret |
| minio.endpoint | string | `"http://m8flow-minio:9000"` | MinIO endpoint used by the m8flow Keycloak extensions |
| minio.extraParams | string | `""` | Extra MinIO connection parameters |
| nameOverride | string | `""` | String to partially override common.names.name |
| namespaceOverride | string | `""` | String to fully override common.names.namespace |
| nodeAffinityPreset.key | string | `""` | Node label key to match. Ignored if `affinity` is set. |
| nodeAffinityPreset.type | string | `""` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| nodeAffinityPreset.values | list | `[]` | Node label values to match. Ignored if `affinity` is set. |
| nodeSelector | object | `{}` | Node labels for pod assignment |
| pdb.create | bool | `true` | Enable/disable a Pod Disruption Budget creation |
| pdb.maxUnavailable | string | `""` | Maximum number/percentage of pods that may be made unavailable. Defaults to `1` if both `pdb.minAvailable` and `pdb.maxUnavailable` are empty. |
| pdb.minAvailable | string | `""` | Minimum number/percentage of pods that should remain scheduled |
| podAffinityPreset | string | `""` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podAnnotations | object | `{}` | Annotations for Keycloak pods |
| podAntiAffinityPreset | string | `"soft"` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` |
| podLabels | object | `{}` | Extra labels for Keycloak pods |
| podManagementPolicy | string | `"Parallel"` | Pod management policy for the Keycloak StatefulSet |
| podSecurityContext.enabled | bool | `true` | Enabled Keycloak pods' Security Context |
| podSecurityContext.fsGroup | int | `1000` | Set Keycloak pod's Security Context fsGroup |
| podSecurityContext.fsGroupChangePolicy | string | `"Always"` | Set filesystem group change policy |
| podSecurityContext.supplementalGroups | list | `[]` | Set filesystem extra groups |
| podSecurityContext.sysctls | list | `[]` | Set kernel settings using the sysctl interface |
| priorityClassName | string | `""` | Keycloak pods' Priority Class Name |
| proxyHeaders | string | `"xforwarded"` | Set Keycloak proxy headers Required - Keycloak rejects an empty value outright ("Expected values are: forwarded, xforwarded"). xforwarded matches the AWS ALB / typical ingress-controller convention (X-Forwarded-* headers). |
| redis.host | string | `""` | Redis host used by the m8flow Keycloak extensions |
| replicaCount | int | `1` | Number of Keycloak replicas to deploy |
| resources | object | `{"limits":{"cpu":"800m","memory":"3Gi"},"requests":{"cpu":"600m","memory":"2560Mi"}}` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) |
| resourcesPreset | string | `"small"` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). |
| revisionHistoryLimitCount | int | `10` | Number of controller revisions to keep |
| schedulerName | string | `""` | Use an alternate scheduler, e.g. "stork". |
| service.annotations | object | `{}` | Additional custom annotations for Keycloak service |
| service.clusterIP | string | `""` | Keycloak service clusterIP IP e.g: clusterIP: None |
| service.externalTrafficPolicy | string | `"Cluster"` | Enable client source IP preservation |
| service.extraPorts | list | `[]` | Extra port to expose on Keycloak service |
| service.headless.annotations | object | `{}` | Annotations for the headless service. |
| service.headless.extraPorts | list | `[]` | Extra ports to expose on Keycloak headless service |
| service.http.enabled | bool | `true` | Enable http port on service |
| service.loadBalancerIP | string | `""` | loadBalancerIP for the SuiteCRM Service (optional, cloud specific) |
| service.loadBalancerSourceRanges | list | `[]` | Address that are allowed when service is LoadBalancer |
| service.nodePorts.http | string | `""` | Node port for HTTP |
| service.nodePorts.https | string | `""` | Node port for HTTPS |
| service.ports.http | int | `6842` | Keycloak service HTTP port |
| service.sessionAffinity | string | `"None"` | Control where client requests go, to the same pod or round-robin Values: ClientIP or None |
| service.sessionAffinityConfig | object | `{}` | Additional settings for the sessionAffinity sessionAffinityConfig: |
| service.type | string | `"ClusterIP"` | Kubernetes service type |
| serviceAccount.annotations | object | `{}` | Additional Service Account annotations (evaluated as a template) |
| serviceAccount.automountServiceAccountToken | bool | `true` | Automount service account token for the server service account |
| serviceAccount.create | bool | `true` | Specifies whether a ServiceAccount should be created |
| serviceAccount.extraLabels | object | `{}` | Additional Service Account labels (evaluated as a template) |
| serviceAccount.name | string | `""` | The name of the ServiceAccount to use. |
| sidecars | list | `[]` | Add additional sidecar containers to the Keycloak pods |
| statefulsetAnnotations | object | `{}` | Optionally add extra annotations on the StatefulSet resource |
| terminationGracePeriodSeconds | string | `""` | Seconds Keycloak pod needs to terminate gracefully |
| tolerations | list | `[]` | Tolerations for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology Spread Constraints for pod assignment spread across your cluster among failure-domains. Evaluated as a template |
| updateStrategy.type | string | `"RollingUpdate"` | Keycloak StatefulSet type |
| useHelmHooks | bool | `true` | Enable use of Helm hooks if needed, e.g. on post-install jobs |
| usePasswordFiles | bool | `true` | Mount credentials as files instead of using environment variables |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
