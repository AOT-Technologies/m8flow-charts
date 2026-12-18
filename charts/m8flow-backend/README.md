# m8flow-backend

![Version: 2.0.4](https://img.shields.io/badge/Version-2.0.4-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

The m8flow API: a Python (Flask) service that runs BPMN/DMN processes, forms and tenant administration. The pod has two containers: the API on port 8000 and an nginx sidecar that strips the `/api` prefix from requests coming through the ingress.

A post-install/post-upgrade hook Job (`keycloakMasterAdminInit`) runs the backend's `bin/ensure_keycloak_master_super_admin.sh` with the `m8flow-keycloak` image, so the Keycloak master super-admin exists after every install or upgrade.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-backend oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-backend \
  --version 2.0.4 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-backend --version 2.0.4
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-backend --version 2.0.4
```

Upgrade or remove it:

```console
helm upgrade m8flow-backend oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-backend --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-backend -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-backend:2.0.4 \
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
| `image.tag` | A released m8flow-backend tag (X.Y.Z-rc), the same on m8flow-backend and m8flow-celery-worker |
| `existingSecret` | Secret with the backend's credentials, loaded with envFrom. It is created outside Helm from AWS Secrets Manager (m8flow-<env>-app-secrets), so no secret ever lands in values or in Helm's release history. Expected keys: |
| `keycloakMasterAdminInit.image` | The m8flow-keycloak image (it provides kcadm.sh) |

## Prerequisites

- PostgreSQL reachable from the cluster. The connection details are in the Secret named in `existingSecret`, never in values.
- `m8flow-iam` (Keycloak), `m8flow-redis` (Celery broker), `m8flow-nats` and `m8flow-minio` installed in the same namespace.
- Two ReadWriteMany PersistentVolumeClaims for process models and templates (`processModels.persistence.existingClaim`, `templates.persistence.existingClaim`). The worker charts mount the same claims.
- An ingress controller. The defaults target the AWS Load Balancer Controller (`ingressClassName: alb`).

## Persistence

| Mount | Values | Shared with |
|-------|--------|-------------|
| `/app/process_models` | `processModels.persistence.*` | celery-worker, nats-consumer, notification-worker |
| `/app/templates` | `templates.persistence.*` | the same workers |

Both use pre-created claims; the chart never provisions storage. Use `subPath` to give a release its own directory on a shared volume.

## Ingress

With `ingress.enabled=true` the API is exposed on the path in `ingress.path` (default `/api/*`). The nginx sidecar removes the `/api` prefix before the request reaches the API. The backend also serves its own OAuth callback under `/v1.0/*`.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| ExtraContainer.image.pullPolicy | string | `"IfNotPresent"` | nginx sidecar image pull policy |
| ExtraContainer.image.registry | string | `"docker.io"` | nginx sidecar image registry |
| ExtraContainer.image.repository | string | `"nginxinc/nginx-unprivileged"` | nginx sidecar image repository |
| ExtraContainer.image.tag | string | `"1.31.7"` | nginx sidecar image tag. Pinned; update it deliberately |
| affinity | object | `{}` | Affinity for pod assignment |
| args | list | `[]` | Override default container args (useful when using custom images) |
| automountServiceAccountToken | bool | `true` | Mount Service Account token in pod |
| autoscaling.behavior.scaleDown.policies | list | `[{"periodSeconds":300,"type":"Pods","value":1}]` | HPA scaling policies when scaling down e.g: Policy to scale one pod in 300s |
| autoscaling.behavior.scaleDown.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling down |
| autoscaling.behavior.scaleDown.stabilizationWindowSeconds | int | `300` | The number of seconds for which past recommendations should be considered while scaling down |
| autoscaling.behavior.scaleUp.policies | list | `[]` | HPA scaling policies when scaling up e.g: Policy to scale 20% of the pod in 60s |
| autoscaling.behavior.scaleUp.selectPolicy | string | `"Max"` | The priority of policies that the autoscaler will apply when scaling up |
| autoscaling.behavior.scaleUp.stabilizationWindowSeconds | int | `120` | The number of seconds for which past recommendations should be considered while scaling up |
| autoscaling.enabled | bool | `false` | Enable autoscaling for m8flow-backend |
| autoscaling.maxReplicas | int | `11` | Maximum number of m8flow-backend replicas |
| autoscaling.minReplicas | int | `1` | Minimum number of m8flow-backend replicas |
| autoscaling.targetCPU | string | `""` | Target CPU utilization percentage |
| autoscaling.targetMemory | string | `""` | Target Memory utilization percentage |
| command | list | `[]` | Override default container command (useful when using custom images) |
| commonAnnotations | object | `{}` | Annotations to add to all deployed objects |
| commonLabels | object | `{}` | Labels to add to all deployed objects |
| config | object | `{"FORWARDED_ALLOW_IPS":"*","KEYCLOAK_HOSTNAME":"","KEYCLOAK_REALM":"m8flow","KEYCLOAK_URL":"http://m8flow-iam:6842","M8FLOW_APP_PUBLIC_BASE_URL":"","M8FLOW_BACKEND_BPMN_SPEC_ABSOLUTE_DIR":"/app/process_models","M8FLOW_BACKEND_CELERY_ENABLED":"true","M8FLOW_BACKEND_CONNECTOR_PROXY_URL":"http://m8flow-connector-proxy:8004","M8FLOW_BACKEND_CORS_ALLOW_ORIGINS":"","M8FLOW_BACKEND_ENV":"production","M8FLOW_BACKEND_LOG_LEVEL":"INFO","M8FLOW_BACKEND_PORT":"8000","M8FLOW_BACKEND_UPGRADE_DB":"true","M8FLOW_BACKEND_URL":"","M8FLOW_BACKEND_URL_FOR_FRONTEND":"","M8FLOW_CELERY_BROKER_URL":"redis://m8flow-redis:6379/0","M8FLOW_FRONTEND_BASE_URL":"","M8FLOW_KEYCLOAK_ADDITIONAL_LOGOUT_REDIRECT_URIS":"","M8FLOW_KEYCLOAK_MASTER_REALM":"master","M8FLOW_KEYCLOAK_PUBLIC_ISSUER_BASE":"","M8FLOW_KEYCLOAK_SHARED_REALM":"m8flow","M8FLOW_KEYCLOAK_SPOKE_CLIENT_ID":"m8flow-backend","M8FLOW_KEYCLOAK_URL":"http://m8flow-iam:6842","M8FLOW_LOAD_SAMPLE_TEMPLATES":"true","M8FLOW_NATS_ENABLED":"true","M8FLOW_TEMPLATES_STORAGE_DIR":"/app/templates"}` | Non-secret settings, rendered into the ConfigMap and loaded with envFrom. Values may be templates. Names are what the next-gen backend reads (m8flow_backend/config and startup/env_var_mapper). The public URLs have no default: set them per environment. |
| containerPorts.http | int | `8000` | Container HTTP port |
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
| diagnosticMode.args | list | `["infinity"]` | Args to override all containers in the deployment |
| diagnosticMode.command | list | `["sleep"]` | Command to override all containers in the deployment |
| diagnosticMode.enabled | bool | `false` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) |
| existingSecret | string | `""` | Required. Secret with the backend's credentials, loaded with envFrom. It is created outside Helm from AWS Secrets Manager (m8flow-<env>-app-secrets), so no secret ever lands in values or in Helm's release history. Expected keys: |
| extraEnvVars | list | `[{"name":"M8FLOW_BACKEND_USE_UV","value":"false"}]` | Extra environment variables to be set on formsflow api container |
| extraEnvVarsCM | string | `""` | Name of existing ConfigMap containing extra env vars |
| extraVolumeMounts | object | `{}` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) extraVolumeMounts: |
| extraVolumes | object | `{}` | Array to add extra volumes (evaluated as a template) extraVolumes: |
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
| ingress.enabled | bool | `true` | Enable ingress record generation for m8flow-backend |
| ingress.extraHosts | list | `[]` | An array with additional hostname(s) to be covered with the ingress record e.g: extraHosts: |
| ingress.extraPaths | list | `[]` | Any additional arbitrary paths that may need to be added to the ingress under the main host. |
| ingress.extraRules | list | `[]` | Additional rules to be covered with this ingress record |
| ingress.extraTls | list | `[]` | The tls configuration for additional hostnames to be covered with this ingress record. |
| ingress.hostname | string | `"m8flow-backend.local"` | Default host for the ingress record (evaluated as template) |
| ingress.ingressClassName | string | `""` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) This is supported in Kubernetes 1.18+ and required if you have more than one IngressClass marked as the default for your cluster . |
| ingress.labels | object | `{}` | Additional labels for the Ingress resource. |
| ingress.path | string | `"/api/*"` | Default path for the ingress record (evaluated as template) With `pathType: ImplementationSpecific` (this chart's default) the AWS ALB controller uses this string as a literal ALB rule path pattern - no implicit wildcard like Prefix pathType gets. Without the trailing /*, the ALB rule only matches the exact path "/api", not "/api/anything", so every real API call falls through to the next rule (confirmed: |
| ingress.pathType | string | `"ImplementationSpecific"` | Ingress path type |
| ingress.secrets | list | `[]` | If you're providing your own certificates, please use this to add the certificates as secrets key and certificate should start with -----BEGIN CERTIFICATE----- or |
| ingress.selfSigned | bool | `false` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm |
| ingress.servicePort | int | `8080` | Backend service port to use Default is http. Alternative is https. |
| ingress.tls | bool | `false` | Enable TLS configuration for the host defined at `ingress.hostname` parameter TLS certificates will be retrieved from a TLS secret with name: `{{- printf "%s-tls" (tpl .Values.ingress.hostname .) }}` You can: |
| keycloakMasterAdminInit | object | `{"activeDeadlineSeconds":600,"enabled":true,"image":"","keycloakInternalUrl":"http://m8flow-iam:6842"}` | Post-install/upgrade Job that runs the backend's own bin/ensure_keycloak_master_super_admin.sh (as docker compose does): the master-realm `m8flow-backend` client and `super-admin` role, and the shared realm's spoke client (secret, redirect and post-logout URIs), which |
| lifecycleHooks | object | `{}` | for the m8flow-backend container(s) to automate configuration before or after startup |
| livenessProbe.enabled | bool | `true` | Enable the probe |
| livenessProbe.failureThreshold | int | `3` | Consecutive failures before the probe is considered failed |
| livenessProbe.httpGet.path | string | `"/v1.0/healthy"` | HTTP path the probe requests |
| livenessProbe.httpGet.port | string | `"http"` | Port the probe connects to |
| livenessProbe.periodSeconds | int | `20` | Seconds between probes |
| livenessProbe.timeoutSeconds | int | `5` | Seconds before a probe times out |
| maxSizePayload | string | `"50M"` | Largest request body the nginx sidecar accepts (`client_max_body_size`). Raise it for big BPMN or file uploads |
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
| podLabels | object | `{}` | Extra labels for m8flow-backend pods |
| podSecurityContext.enabled | bool | `false` | Enabled m8flow-backend pods' Security Context |
| podSecurityContext.fsGroup | int | `1001` | Set m8flow-backend pod's Security Context fsGroup |
| podSecurityContext.fsGroupChangePolicy | string | `"Always"` | Set filesystem group change policy |
| podSecurityContext.supplementalGroups | list | `[]` | Set filesystem extra groups |
| podSecurityContext.sysctls | list | `[]` | Set kernel settings using the sysctl interface |
| priorityClassName | string | `""` | Pod priority |
| processModels.persistence.accessModes | list | `["ReadWriteOnce"]` | Persistent Volume Access Modes |
| processModels.persistence.annotations | object | `{}` | Persistent Volume Claim annotations |
| processModels.persistence.enabled | bool | `true` | Enable persistence on Redis&reg; If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. |
| processModels.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| processModels.persistence.labels | object | `{}` | Persistent Volume Claim labels |
| processModels.persistence.size | string | `"2Gi"` | Size of data volume |
| processModels.persistence.storageClass | string | `""` | Storage class of backing PVC If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is |
| processModels.persistence.subPath | string | `""` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services |
| readinessProbe.enabled | bool | `true` | Enable the probe |
| readinessProbe.failureThreshold | int | `3` | Consecutive failures before the probe is considered failed |
| readinessProbe.httpGet.path | string | `"/v1.0/readyz"` | HTTP path the probe requests |
| readinessProbe.httpGet.port | string | `"http"` | Port the probe connects to |
| readinessProbe.periodSeconds | int | `10` | Seconds between probes |
| readinessProbe.timeoutSeconds | int | `5` | Seconds before a probe times out |
| replicaCount | int | `1` | Number of pod replicas |
| resources | object | `{"limits":{"cpu":"300m","memory":"1Gi"},"requests":{"cpu":"200m","memory":"512Mi"}}` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) |
| resourcesPreset | string | `"small"` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). |
| schedulerName | string | `""` | Name of the k8s scheduler (other than default) |
| service.annotations | object | `{}` | Annotations for m8flow-backend service |
| service.clusterIP | string | `""` | Static clusterIP or None for headless services |
| service.externalTrafficPolicy | string | `""` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer |
| service.headless.annotations | object | `{}` | Annotations for the headless service. |
| service.loadBalancerIP | string | `""` | loadBalancerIP if service type is `LoadBalancer` |
| service.loadBalancerSourceRanges | list | `[]` | Addresses that are allowed when service is LoadBalancer |
| service.ports | list | `[{"name":"http","port":8000,"protocol":"TCP","targetPort":"http"},{"name":"nginx","port":8080,"protocol":"TCP","targetPort":8080}]` | m8flow-backend service ports (evaluated as a template) |
| service.sessionAffinity | string | `"None"` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" If "ClientIP", consecutive client requests will be directed to the same Pod |
| service.sessionAffinityConfig | object | `{}` | Additional settings for the sessionAffinity sessionAffinityConfig: |
| service.type | string | `"ClusterIP"` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| sidecars | object | `{}` | Extra sidecar containers for the pods |
| startupProbe.enabled | bool | `true` | Enable the probe |
| startupProbe.failureThreshold | int | `60` | Consecutive failures before the probe is considered failed |
| startupProbe.httpGet.path | string | `"/v1.0/healthy"` | HTTP path the probe requests |
| startupProbe.httpGet.port | string | `"http"` | Port the probe connects to |
| startupProbe.periodSeconds | int | `10` | Seconds between probes |
| startupProbe.timeoutSeconds | int | `5` | Seconds before a probe times out |
| templates.persistence.accessModes | list | `["ReadWriteOnce"]` | Persistent Volume Access Modes |
| templates.persistence.annotations | object | `{}` | Persistent Volume Claim annotations |
| templates.persistence.enabled | bool | `true` | Enable persistence on Redis&reg; If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. |
| templates.persistence.existingClaim | string | `""` | Name of an existing PersistentVolumeClaim to mount |
| templates.persistence.labels | object | `{}` | Persistent Volume Claim labels |
| templates.persistence.selector | object | `{}` | Selector to bind the claim to a specific PersistentVolume |
| templates.persistence.size | string | `"2Gi"` | Size of data volume |
| templates.persistence.storageClass | string | `""` | Storage class of backing PVC If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is |
| templates.persistence.subPath | string | `""` | The subdirectory of the volume to mount to, useful in dev environments and one PV for multiple services |
| terminationGracePeriodSeconds | string | `""` | In seconds, time the given to the m8flow-backend pod needs to terminate gracefully |
| tolerations | list | `[]` | Tolerations for pod assignment |
| topologySpreadConstraints | list | `[]` | Topology Spread Constraints for pod assignment |
| updateStrategy.rollingUpdate.maxSurge | string | `"25%"` | Pods that may be created above the desired count during a rolling update |
| updateStrategy.rollingUpdate.maxUnavailable | string | `"25%"` | Pods that may be unavailable during a rolling update |
| updateStrategy.type | string | `"RollingUpdate"` | Set up update strategy for m8flow-backend installation. |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
