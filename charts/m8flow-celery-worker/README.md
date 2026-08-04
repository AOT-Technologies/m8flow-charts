# m8flow Celery Worker

m8flow Celery Worker handles asynchronous background tasks, script tasks, and scheduled job processing for the m8flow platform. It reuses the core `m8flow-backend` image (`m8flow/m8flow-backend`) to execute Celery worker processes.

## Introduction

This chart bootstraps a `m8flow-celery-worker` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-celery-worker`)
- External PostgreSQL Database (`m8flow-postgres`)
- Redis (`m8flow-redis` chart)
- NATS (`m8flow-nats` chart)
- MinIO (`m8flow-minio` chart)
- Shared EFS persistent volumes applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Build/update chart dependencies:

```bash
helm dependency update charts/m8flow-celery-worker
```

2. Retrieve database and secret credentials from AWS Secrets Manager / Kubernetes secrets:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-celery-worker charts/m8flow-celery-worker -n demo --reuse-values \
  --set database.uri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 1000m
    memory: 2Gi
  requests:
    cpu: 250m
    memory: 512Mi
```

## Persistence

`m8flow-celery-worker` requires shared persistent storage to read BPMN process models and execute script tasks:

- **Process Models**: Mounted at `/app/process_models` (bound to static EFS PVC `m8flow-demo-process-models`).
- **Templates**: Mounted at `/app/templates` (bound to static EFS PVC `m8flow-demo-templates`).

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `docker.io` |
| `image.repository` | Configuration parameter for `image.repository` | `m8flow/m8flow-backend` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. MUST match m8flow-backend's tag — see the comment there. All m8flow-backend-image consumers share one DB/Alembic migration chain. | `1.0.6-rc` |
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
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-celery-worker pod needs to terminate gracefully | `""` |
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
| `podLabels` | Extra labels for m8flow-celery-worker pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-celery-worker pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-celery-worker pod's Security Context fsGroup | `1001` |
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
| `command` | Override default container command (useful when using custom images) | `[bash, ./m8flow-backend/bin/run_m8flow_celery_worker.sh]` |
| `args` | Override default container args (useful when using custom images) | `[]` |
| `lifecycleHooks` | For the m8flow-celery-worker container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow documents-api container | `[{name: M8FLOW_BACKEND_USE_UV, value: 'false'}]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `[]` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `[]` |
| `processModels.persistence.enabled` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `true` |
| `processModels.persistence.existingClaim` | Existing PVC (required when enabled=true - see templates/deployment.yaml's fail() guard) | `""` |
| `processModels.persistence.subPath` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `""` |
| `processModels.persistence.storageClass` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `""` |
| `processModels.persistence.annotations` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `{}` |
| `processModels.persistence.labels` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `{}` |
| `processModels.persistence.accessModes` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `[ReadWriteOnce]` |
| `processModels.persistence.size` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `2Gi` |
| `processModels.persistence.selector` | This component needs to see the exact same process_models files m8flow-backend and m8flow-nats-consumer write, not its own private, wiped-on-restart copy - same shared, statically-provisioned EFS PVC, same persistence.existingClaim mechanism as those two charts (see m8flow-deployment/k8s/efs-shared-volumes.yaml for how the PVC is provisioned). Mount path must match bpmnSpecAbsoluteDir exactly (both default to /app/process_models) - the app reads/writes at whatever that config value says, not wherever a volume happens to be mounted. | `{}` |
| `templates.persistence.enabled` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `true` |
| `templates.persistence.existingClaim` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `""` |
| `templates.persistence.subPath` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `""` |
| `templates.persistence.storageClass` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `""` |
| `templates.persistence.annotations` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `{}` |
| `templates.persistence.labels` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `{}` |
| `templates.persistence.accessModes` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `[ReadWriteOnce]` |
| `templates.persistence.size` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `2Gi` |
| `templates.persistence.selector` | Same sharing rationale as processModels above - shared with m8flow-backend/ m8flow-nats-consumer via the same PVC. Mount path (/app/templates, hardcoded in templates/deployment.yaml) must match what the app itself expects - this chart has no separate "templates storage dir" config value the way backend's templates.storageDir is, the app-side path is fixed. | `{}` |
| `existingSecret` | Configuration parameter for `existingSecret` | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-celery-worker installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-celery-worker | `false` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `Prefix` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-celery-worker.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/` |
| `ingress.servicePort` | Backend service port to use | `5555` |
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
| `resources.limits.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `200m` |
| `resources.limits.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `1Gi` |
| `resources.requests.cpu` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `100m` |
| `resources.requests.memory` | Set container requests and limits for different resources like CPU or memory (essential for production workloads) | `512Mi` |
| `customStartupProbe` | Custom startup probe for the Web component Custom startup probe for the Web component | `{}` |
| `customLivenessProbe` | Custom liveness probe for the Web component | `{}` |
| `customReadinessProbe` | Custom readiness probe for the Web component | `{}` |
| `service.enabled` | Service parameters | `false` |
| `service.type` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) | `ClusterIP` |
| `service.ports` | [array] m8flow-celery-worker service ports (evaluated as a template) | `[{name: http, port: 5555, protocol: TCP, targetPort: http}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-celery-worker service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `containerPorts.enabled` | Configuration parameter for `containerPorts.enabled` | `false` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `8080` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-celery-worker | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-celery-worker replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-celery-worker replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `flask.app` | Configuration parameter for `flask.app` | `spiffworkflow_backend` |
| `flask.sessionSecretKey` | Configuration parameter for `flask.sessionSecretKey` | `""` |
| `database.uri` | Configuration parameter for `database.uri` | `""` |
| `database.upgradeDb` | Configuration parameter for `database.upgradeDb` | `false` |
| `swUpgradeDb` | Configuration parameter for `swUpgradeDb` | `false` |
| `bpmnSpecAbsoluteDir` | Configuration parameter for `bpmnSpecAbsoluteDir` | `/app/process_models` |
| `connectorProxyUrl` | Port was 6844 (stale/wrong - nothing listens there, confirmed via a live in-cluster connection test) - m8flow-connector-proxy's real service port is 8004 (see §6). | `http://m8flow-connector-proxy:8004` |
| `allowMissingTenantContext` | Configuration parameter for `allowMissingTenantContext` | `false` |
| `m8flowBackgroundSchedulerCreateApp` | Configuration parameter for `m8flowBackgroundSchedulerCreateApp` | `false` |
| `defaultTenantId` | Configuration parameter for `defaultTenantId` | `default` |
| `sqlalchemyEcho` | Configuration parameter for `sqlalchemyEcho` | `false` |
| `wsgiPathPrefix` | Configuration parameter for `wsgiPathPrefix` | `/api` |
| `templatesStorageDir` | Configuration parameter for `templatesStorageDir` | `/app/templates` |
| `redis.host` | Configuration parameter for `redis.host` | `""` |
| `nats.enabled` | Configuration parameter for `nats.enabled` | `true` |
| `nats.url` | Configuration parameter for `nats.url` | `""` |
| `m8flowIam.url` | Configuration parameter for `m8flowIam.url` | `http://m8flow-iam:6842/` |
| `m8flowIam.hostname` | Configuration parameter for `m8flowIam.hostname` | `http://m8flow-iam:6842/` |
| `m8flowIam.adminUser` | Configuration parameter for `m8flowIam.adminUser` | `""` |
| `m8flowIam.adminPassword` | Configuration parameter for `m8flowIam.adminPassword` | `""` |
| `minio.endpoint` | Configuration parameter for `minio.endpoint` | `http://m8flow-minio:9000` |
| `backend.env` | Configuration parameter for `backend.env` | `production` |
| `backend.logLevel` | Configuration parameter for `backend.logLevel` | `INFO` |
| `backend.encryptionLib` | Configuration parameter for `backend.encryptionLib` | `cryptography` |
| `backend.encryptionKey` | Configuration parameter for `backend.encryptionKey` | `""` |
| `backend.permissionsFileAbsolutePath` | Configuration parameter for `backend.permissionsFileAbsolutePath` | `/app/permissions.yml` |
| `backend.corsAllowOrigins` | Configuration parameter for `backend.corsAllowOrigins` | `""` |
| `backend.urlForFrontend` | Configuration parameter for `backend.urlForFrontend` | `""` |
| `backend.openId.clientId` | Configuration parameter for `backend.openId.clientId` | `""` |
| `backend.openId.clientSecretKey` | Configuration parameter for `backend.openId.clientSecretKey` | `""` |
| `backend.openId.serverUrl` | Configuration parameter for `backend.openId.serverUrl` | `""` |
| `backend.openId.isAuthorityForUserGroups` | Configuration parameter for `backend.openId.isAuthorityForUserGroups` | `true` |
| `celery.enabled` | Configuration parameter for `celery.enabled` | `true` |
| `celery.enableEvents` | Configuration parameter for `celery.enableEvents` | `true` |
| `celery.runningInWorker` | Configuration parameter for `celery.runningInWorker` | `false` |
| `celery.brokerUrl` | Configuration parameter for `celery.brokerUrl` | `redis://m8flow-redis:6379/0` |
| `celery.resultBackend` | Configuration parameter for `celery.resultBackend` | `redis://m8flow-redis:6379/0` |
| `celery.autoscale.min` | Configuration parameter for `celery.autoscale.min` | `2` |
| `celery.autoscale.max` | Configuration parameter for `celery.autoscale.max` | `10` |
| `spiffworkflowBackendAuthConfigs.zero.uri` | Configuration parameter for `spiffworkflowBackendAuthConfigs.zero.uri` | `http://m8flow-iam:6842/realms/m8flow` |
| `spiffworkflowBackendAuthConfigs.zero.internalUri` | Configuration parameter for `spiffworkflowBackendAuthConfigs.zero.internalUri` | `http://m8flow-iam:6842/realms/m8flow` |
| `spiffworkflowBackendAuthConfigs.one.uri` | Configuration parameter for `spiffworkflowBackendAuthConfigs.one.uri` | `http://m8flow-iam:6842/realms/master` |
| `spiffworkflowBackendAuthConfigs.one.internalUri` | Configuration parameter for `spiffworkflowBackendAuthConfigs.one.internalUri` | `http://m8flow-iam:6842/realms/master` |
