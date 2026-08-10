# m8flow IAM (Keycloak)

m8flow IAM provides identity management, single sign-on (SSO), realm authentication, multi-tenancy organization support, and RBAC authorization for m8flow. It deploys Keycloak 26 with custom m8flow realm extensions (`m8flow/m8flow-keycloak`).

## Introduction

This chart bootstraps a `m8flow-iam` StatefulSet deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart update (`helm dependency update charts/m8flow-iam`)
- External PostgreSQL Database (AWS RDS PostgreSQL with database `m8flow_keycloak` created)

> **Important:** Install `m8flow-iam` **before** backend-family charts (`m8flow-backend`, `m8flow-nats-consumer`, `m8flow-celery-worker`, `m8flow-celery-flower`, `m8flow-notification-worker`). Those charts auto-detect Keycloak's bootstrap admin credentials from `m8flow-iam`'s Kubernetes Secret.

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-iam
```

2. Retrieve database credentials:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-iam charts/m8flow-iam -n demo --reuse-values \
  --set externalDatabase.host="m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com" \
  --set-string externalDatabase.password="$RDS_PASSWORD" \
  --set ingress.hostname="demo.m8flow.ai" \
  --set ingressClassName=alb \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="20" \
  --set m8flowBackendUrl="https://demo.m8flow.ai" \
  --set m8flowBackendUrlForFrontend="https://demo.m8flow.ai"
```

## Admin Credentials Retrieval

Keycloak admin passwords are auto-generated and preserved across upgrades. Retrieve them via `kubectl`:

```bash
# Master Bootstrap Admin Password:
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' | base64 -d

# Master Super-Admin Password:
kubectl get secret m8flow-iam -n demo -o jsonpath='{.data.KEYCLOAK_SUPER_ADMIN_PASSWORD}' | base64 -d
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 750m
    memory: 768Mi
  requests:
    cpu: 500m
    memory: 512Mi
```

## Ingress & Route Configuration

Exposed paths on the shared ALB (`m8flow-demo`, group order `20`):

- `/realms/*`
- `/admin/*`
- `/resources/*`
- `/robots.txt`

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `global.imageRegistry` | Global Docker Image registry | `""` |
| `global.imagePullSecrets` | Global Docker registry secret names as an array | `[]` |
| `global.defaultStorageClass` | Global default StorageClass for Persistent Volume(s) | `""` |
| `global.security.allowInsecureImages` | Allows skipping image verification | `false` |
| `global.compatibility.openshift.adaptSecurityContext` | Adapt the securityContext sections of the deployment to make them compatible with Openshift restricted-v2 SCC: remove runAsUser, runAsGroup and fsGroup and let the platform use their allowed default IDs. Possible values: auto (apply if the detected running cluster is Openshift), force (perform the adaptation always), disabled (do not perform adaptation) | `auto` |
| `global.compatibility.omitEmptySeLinuxOptions` | If set to true, removes the seLinuxOptions from the securityContexts when it is set to an empty object | `false` |
| `kubeVersion` | Override Kubernetes version reported by .Capabilities | `""` |
| `apiVersions` | Override Kubernetes API versions reported by .Capabilities | `[]` |
| `nameOverride` | String to partially override common.names.name | `""` |
| `fullnameOverride` | String to fully override common.names.fullname | `""` |
| `namespaceOverride` | String to fully override common.names.namespace | `""` |
| `commonLabels` | Labels to add to all deployed objects | `{}` |
| `commonAnnotations` | Annotations to add to all deployed objects | `{}` |
| `clusterDomain` | Default Kubernetes cluster domain | `cluster.local` |
| `extraDeploy` | Array of extra objects to deploy with the release | `[]` |
| `diagnosticMode.enabled` | Enable diagnostic mode (all probes will be disabled and the command will be overridden) | `false` |
| `diagnosticMode.command` | Command to override all containers in the chart release | `[sleep]` |
| `diagnosticMode.args` | Args to override all containers in the chart release | `[infinity]` |
| `useHelmHooks` | Enable use of Helm hooks if needed, e.g. on post-install jobs | `true` |
| `usePasswordFiles` | Mount credentials as files instead of using environment variables | `true` |
| `image.registry` | [default: REGISTRY_NAME] Keycloak image registry | `docker.io` |
| `image.repository` | [default: REPOSITORY_NAME/keycloak] Keycloak image repository | `m8flow/m8flow-keycloak` |
| `image.tag` | M8flow Keycloak image version @skip image.tag Keycloak image tag (immutable tags are recommended) | `1.0.6-rc` |
| `image.digest` | Keycloak image digest in the way sha256:aa.... Please note this parameter, if set, will override the tag | `""` |
| `image.pullPolicy` | Keycloak image pull policy | `IfNotPresent` |
| `image.pullSecrets` | Keycloak image pull secrets | `[]` |
| `image.debug` | Enable Keycloak image debug mode | `false` |
| `auth.adminUser` | Keycloak administrator user | `Admin` |
| `auth.adminPassword` | Keycloak administrator password for the new user | `""` |
| `auth.superAdminUser` | Username for the permanent super-admin account | `""` |
| `auth.superAdminPassword` | Password for that account. If left | `""` |
| `proxyHeaders` | Set Keycloak proxy headers | `xforwarded` |
| `hostnameStrict` | Disables dynamically resolving the hostname from request headers (ignored if ingress.enabled is false). | `true` |
| `httpEnabled` | Force enabling HTTP endpoint (by default is only enabled if TLS is disabled) | `true` |
| `httpRelativePath` | Set the path relative to '/' for serving resources | `/` |
| `configuration` | Configuration parameter for `configuration` | `""` |
| `existingConfigmap` | Name of existing ConfigMap with Keycloak configuration | `""` |
| `extraStartupArgs` | Extra default startup args | `""` |
| `initdbScripts` | Dictionary of initdb scripts | `{}` |
| `initdbScriptsConfigMap` | ConfigMap with the initdb scripts (Note: Overrides `initdbScripts`) | `""` |
| `command` | Override default container command (useful when using custom images) | `[]` |
| `args` | Override default container args (useful when using custom images) | `[start, --import-realm]` |
| `extraEnvVars` | Extra environment variables to be set on Keycloak container | `[]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraEnvVarsSecret` | Name of existing Secret containing extra env vars | `""` |
| `containerPorts.http` | Keycloak HTTP container port | `8080` |
| `extraContainerPorts` | Optionally specify extra list of additional ports for Keycloak container | `[]` |
| `podSecurityContext.enabled` | Enabled Keycloak pods' Security Context | `true` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set Keycloak pod's Security Context fsGroup | `1000` |
| `containerSecurityContext.enabled` | Enabled containers' Security Context | `true` |
| `containerSecurityContext.seLinuxOptions` | [object,nullable] Set SELinux options in container | `{}` |
| `containerSecurityContext.runAsUser` | Set containers' Security Context runAsUser | `1000` |
| `containerSecurityContext.runAsGroup` | Set containers' Security Context runAsGroup | `1000` |
| `containerSecurityContext.runAsNonRoot` | Set container's Security Context runAsNonRoot | `true` |
| `containerSecurityContext.privileged` | Set container's Security Context privileged | `false` |
| `containerSecurityContext.readOnlyRootFilesystem` | Set container's Security Context readOnlyRootFilesystem | `false` |
| `containerSecurityContext.allowPrivilegeEscalation` | Set container's Security Context allowPrivilegeEscalation | `false` |
| `containerSecurityContext.capabilities.drop` | List of capabilities to be dropped | `[ALL]` |
| `containerSecurityContext.seccompProfile.type` | Set container's Security Context seccomp profile | `RuntimeDefault` |
| `resourcesPreset` | Set container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if resources is set (resources is recommended for production). | `small` |
| `resources.limits.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `800m` |
| `resources.limits.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `3Gi` |
| `resources.requests.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `600m` |
| `resources.requests.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `2560Mi` |
| `replicaCount` | Number of Keycloak replicas to deploy | `1` |
| `updateStrategy.type` | Keycloak StatefulSet type | `RollingUpdate` |
| `revisionHistoryLimitCount` | Number of controller revisions to keep | `10` |
| `minReadySeconds` | How many seconds a pod needs to be ready before killing the next, during update | `0` |
| `statefulsetAnnotations` | Optionally add extra annotations on the StatefulSet resource | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in Keycloak pods | `true` |
| `hostAliases` | Deployment pod host aliases | `[]` |
| `podLabels` | Extra labels for Keycloak pods | `{}` |
| `podAnnotations` | Annotations for Keycloak pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `affinity` | Affinity for pod assignment | `{}` |
| `nodeSelector` | Node labels for pod assignment | `{}` |
| `tolerations` | Tolerations for pod assignment | `[]` |
| `topologySpreadConstraints` | Topology Spread Constraints for pod assignment spread across your cluster among failure-domains. Evaluated as a template | `[]` |
| `podManagementPolicy` | Pod management policy for the Keycloak StatefulSet | `Parallel` |
| `priorityClassName` | Keycloak pods' Priority Class Name | `""` |
| `schedulerName` | Use an alternate scheduler, e.g. "stork". | `""` |
| `terminationGracePeriodSeconds` | Seconds Keycloak pod needs to terminate gracefully | `""` |
| `lifecycleHooks` | LifecycleHooks to set additional configuration at startup | `{}` |
| `dnsPolicy` | DNS Policy for pod | `""` |
| `dnsConfig` | DNS Configuration pod | `{}` |
| `enableServiceLinks` | If set to false, disable Kubernetes service links in the pod spec | `true` |
| `extraVolumes` | Optionally specify extra list of additional volumes for Keycloak pods | `[]` |
| `extraVolumeMounts` | Optionally specify extra list of additional volumeMounts for Keycloak container(s) | `[]` |
| `initContainers` | Add additional init containers to the Keycloak pods | `[]` |
| `sidecars` | Add additional sidecar containers to the Keycloak pods | `[]` |
| `service.type` | Kubernetes service type | `ClusterIP` |
| `service.http.enabled` | Enable http port on service | `true` |
| `service.ports.http` | Keycloak service HTTP port | `6842` |
| `service.nodePorts.http` | Node port for HTTP | `""` |
| `service.nodePorts.https` | Node port for HTTPS | `""` |
| `service.extraPorts` | Extra port to expose on Keycloak service | `[]` |
| `service.sessionAffinity` | Control where client requests go, to the same pod or round-robin | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.clusterIP` | Keycloak service clusterIP IP | `""` |
| `service.loadBalancerIP` | LoadBalancerIP for the SuiteCRM Service (optional, cloud specific) | `""` |
| `service.loadBalancerSourceRanges` | Address that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | Enable client source IP preservation | `Cluster` |
| `service.annotations` | Additional custom annotations for Keycloak service | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `service.headless.extraPorts` | Extra ports to expose on Keycloak headless service | `[]` |
| `ingress.enabled` | Enable ingress record generation for Keycloak | `true` |
| `ingress.pathType` | Ingress path type | `ImplementationSpecific` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `keycloak.local` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (evaluated as template) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.path` | Default path for the ingress record | `/realms/*` |
| `ingress.servicePort` | Backend service port to use | `http` |
| `ingress.annotations` | [object] Additional annotations for the Ingress resource. To enable certificate autogeneration, place here your cert-manager annotations. | `{}` |
| `ingress.labels` | Additional labels for the Ingress resource. | `{}` |
| `ingress.tls` | Enable TLS configuration for the host defined at `ingress.hostname` parameter | `false` |
| `ingress.selfSigned` | Create a TLS secret for this ingress record using self-signed certificates generated by Helm | `false` |
| `ingress.extraHosts` | An array with additional hostname(s) to be covered with the ingress record | `[]` |
| `ingress.extraPaths` | Any additional arbitrary paths that may need to be added to the ingress under the main host. | `[{backend: {service: {name: m8flow-iam, port: {name: http}}}, path: /resources/*,     pathType: ImplementationSpecific}, {backend: {service: {name: m8flow-iam, port: {           name: http}}}, path: /admin/*, pathType: ImplementationSpecific}, {backend: {       service: {name: m8flow-iam, port: {name: http}}}, path: /robots.txt, pathType: ImplementationSpecific}]` |
| `ingress.extraTls` | The tls configuration for additional hostnames to be covered with this ingress record. | `[]` |
| `ingress.secrets` | If you're providing your own certificates, please use this to add the certificates as secrets | `[]` |
| `ingress.extraRules` | Additional rules to be covered with this ingress record | `[]` |
| `serviceAccount.create` | Specifies whether a ServiceAccount should be created | `true` |
| `serviceAccount.name` | The name of the ServiceAccount to use. | `""` |
| `serviceAccount.annotations` | Additional Service Account annotations (evaluated as a template) | `{}` |
| `serviceAccount.automountServiceAccountToken` | Automount service account token for the server service account | `true` |
| `serviceAccount.extraLabels` | Additional Service Account labels (evaluated as a template) | `{}` |
| `pdb.create` | Enable/disable a Pod Disruption Budget creation | `true` |
| `pdb.minAvailable` | Minimum number/percentage of pods that should remain scheduled | `""` |
| `pdb.maxUnavailable` | Maximum number/percentage of pods that may be made unavailable. Defaults to `1` if both `pdb.minAvailable` and `pdb.maxUnavailable` are empty. | `""` |
| `autoscaling.vpa.enabled` | Enable VPA for Keycloak pods | `false` |
| `autoscaling.vpa.annotations` | Annotations for VPA resource | `{}` |
| `autoscaling.vpa.controlledResources` | VPA List of resources that the vertical pod autoscaler can control. Defaults to cpu and memory | `[]` |
| `autoscaling.vpa.maxAllowed` | VPA Max allowed resources for the pod | `{}` |
| `autoscaling.vpa.minAllowed` | VPA Min allowed resources for the pod | `{}` |
| `autoscaling.vpa.updatePolicy.updateMode` | Autoscaling update policy | `Auto` |
| `autoscaling.hpa.enabled` | Enable HPA for Keycloak pods | `false` |
| `autoscaling.hpa.minReplicas` | Minimum number of Keycloak replicas | `1` |
| `autoscaling.hpa.maxReplicas` | Maximum number of Keycloak replicas | `11` |
| `autoscaling.hpa.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.hpa.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.hpa.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.hpa.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.hpa.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.hpa.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.hpa.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.hpa.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `defaultInitContainers.prepareWriteDirs.enabled` | Enable init container that copies writable directories to an empty dir | `false` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.enabled` | Enabled "prepare-write-dirs" init-containers' Security Context | `true` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.seLinuxOptions` | [object,nullable] Set SELinux options in "prepare-write-dirs" init-containers | `{}` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsUser` | Set runAsUser in "prepare-write-dirs" init-containers' Security Context | `1001` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsGroup` | Set runAsGroup in "prepare-write-dirs" init-containers' Security Context | `1001` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.runAsNonRoot` | Set runAsNonRoot in "prepare-write-dirs" init-containers' Security Context | `true` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.privileged` | Set privileged in "prepare-write-dirs" init-containers' Security Context | `false` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.readOnlyRootFilesystem` | Set readOnlyRootFilesystem in "prepare-write-dirs" init-containers' Security Context | `true` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.allowPrivilegeEscalation` | Set allowPrivilegeEscalation in "prepare-write-dirs" init-containers' Security Context | `false` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.capabilities.drop` | List of capabilities to be dropped in "prepare-write-dirs" init-containers | `[ALL]` |
| `defaultInitContainers.prepareWriteDirs.containerSecurityContext.seccompProfile.type` | Set seccomp profile in "prepare-write-dirs" init-containers | `RuntimeDefault` |
| `defaultInitContainers.prepareWriteDirs.resourcesPreset` | Set Keycloak "prepare-write-dirs" init container resources according to one common preset (allowed values: none, nano, micro, small, medium, large, xlarge, 2xlarge). This is ignored if defaultInitContainers.prepareWriteDirs.resources is set (defaultInitContainers.prepareWriteDirs.resources is recommended for production). | `nano` |
| `defaultInitContainers.prepareWriteDirs.resources` | Set Keycloak "prepare-write-dirs" init container requests and limits for different resources like CPU or memory (essential for production workloads) | `{}` |
| `externalDatabase.host` | Database host | `""` |
| `externalDatabase.port` | Database port number | `5432` |
| `externalDatabase.user` | Non-root username for Keycloak | `postgres` |
| `externalDatabase.database` | Keycloak database name | `m8flow_keycloak` |
| `externalDatabase.schema` | Keycloak database schema | `public` |
| `externalDatabase.password` | Password for the non-root username for Keycloak | `""` |
| `externalDatabase.existingSecret` | Name of an existing secret resource containing the database credentials | `""` |
| `externalDatabase.existingSecretUserKey` | Name of an existing secret key containing the database user | `""` |
| `externalDatabase.existingSecretPasswordKey` | Name of an existing secret key containing the database credentials | `""` |
| `keycloakRealm` | Configuration parameter for `keycloakRealm` | `m8flow` |
| `m8flowBackendUrl` | Read by the custom entrypoint to set OAuth/logout redirect URIs - see templates/configmap.yaml for detail. Set both to the real public URL frontend/backend are actually reached at once one exists (e.g. https://demo.m8flow.ai for both, since they share one ALB/domain here). | `""` |
| `m8flowBackendUrlForFrontend` | Configuration parameter for `m8flowBackendUrlForFrontend` | `""` |
| `redis.host` | Configuration parameter for `redis.host` | `""` |
| `minio.endpoint` | Configuration parameter for `minio.endpoint` | `http://m8flow-minio:9000` |
| `minio.annotations` | Configuration parameter for `minio.annotations` | `{}` |
| `minio.extraParams` | Configuration parameter for `minio.extraParams` | `""` |
