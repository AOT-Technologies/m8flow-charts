# m8flow Notification Worker

m8flow Notification Worker listens to NATS notification topics (`m8flow.notifications.>`) and periodically executes notification sweeps (every 60s) to dispatch emails, Slack alerts, and external notifications. It reuses the core `m8flow-backend` image (`m8flow/m8flow-backend`).

## Introduction

This chart bootstraps a `m8flow-notification-worker` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency update charts/m8flow-notification-worker`)
- PostgreSQL database (`m8flow-postgres`)
- `m8flow-nats` event broker release running
- `m8flow-iam` (Keycloak) installed in the same namespace
- Shared EFS persistent volume applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-notification-worker
```

2. Retrieve database, NATS, and application secrets:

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
helm upgrade --install m8flow-notification-worker charts/m8flow-notification-worker -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.urlForFrontend="https://demo.m8flow.ai" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  --set keycloak.url="https://demo.m8flow.ai" \
  --set keycloak.hostname="https://demo.m8flow.ai" \
  --set openId.clientId="m8flow-backend" \
  --set openId.serverUrl="https://demo.m8flow.ai/realms/m8flow" \
  --set openId.clientSecretKey="$OIDC_CLIENT_SECRET" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string processModels.persistence.subPath=process_models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-notification-worker-data \
  --set-string templates.persistence.subPath=templates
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

`m8flow-notification-worker` binds to a dedicated EFS PVC (`m8flow-demo-notification-worker-data`), mounted with subPaths:

- **Process Models**: `/data/process_models` (subPath: `process_models`)
- **Templates**: `/data/templates` (subPath: `templates`)

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `image.registry` | Configuration parameter for `image.registry` | `docker.io` |
| `image.repository` | Configuration parameter for `image.repository` | `m8flow/m8flow-backend` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. MUST match m8flow-backend's tag — see the comment there. All m8flow-backend-image consumers share one DB/Alembic migration chain. Also: notification_worker.py itself doesn't exist before 1.0.6-rc. | `1.0.6-rc` |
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
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-notification-worker pod needs to terminate gracefully | `""` |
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
| `podLabels` | Extra labels for m8flow-notification-worker pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-notification-worker pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-notification-worker pod's Security Context fsGroup | `1001` |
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
| `command` | Override default container command (useful when using custom images) | `[sh, -c, "if [ \"$M8FLOW_NATS_ENABLED\" = \"true\" ]; then\n  PYTHONPATH=/app:/app/m8flow-backend/src:/app/spiffworkflow-backend/src\     \ \\\n  exec python m8flow-nats-consumer/notification_worker.py\nelse\n  echo\     \ \"M8FLOW_NATS_ENABLED is not true. Notification worker idling.\"\n  exec tail\     \ -f /dev/null\nfi\n"]` |
| `args` | Override default container args (useful when using custom images) | `[]` |
| `lifecycleHooks` | For the m8flow-notification-worker container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow documents-api container | `[{name: M8FLOW_BACKEND_USE_UV, value: 'false'}]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `sidecars` | Sidecars configuration | `{}` |
| `ExtraContainer` | Configuration parameter for `ExtraContainer` | `{}` |
| `auth.existingSecret` | Existing secret containing password,username,dbname and | `""` |
| `auth.annotations` | Configuration parameter for `auth.annotations` | `{}` |
| `updateStrategy.type` | Set up update strategy for m8flow-notification-worker installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-notification-worker | `false` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `ImplementationSpecific` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-notification-worker.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/` |
| `ingress.servicePort` | Backend service port to use | `""` |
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
| `service.enabled` | Enable the Service | `false` |
| `service.type` | Kubernetes service type (`ClusterIP`, `NodePort`, or `LoadBalancer`) | `ClusterIP` |
| `service.ports` | [array] m8flow-notification-worker service ports (evaluated as a template) | `{}` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-notification-worker service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `containerPorts.enabled` | Configuration parameter for `containerPorts.enabled` | `false` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `5555` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-notification-worker | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-notification-worker replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-notification-worker replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `processModels.persistence.enabled` | If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. | `true` |
| `processModels.persistence.existingClaim` | Existing PVC (optional) | `""` |
| `processModels.persistence.subPath` | Configuration parameter for `processModels.persistence.subPath` | `""` |
| `processModels.persistence.storageClass` | If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is set, choosing the default provisioner.  (gp2 on AWS, standard on GKE, AWS & OpenStack) | `""` |
| `processModels.persistence.annotations` | Configuration parameter for `processModels.persistence.annotations` | `{}` |
| `processModels.persistence.labels` | Configuration parameter for `processModels.persistence.labels` | `{}` |
| `processModels.persistence.accessModes` | Configuration parameter for `processModels.persistence.accessModes` | `[ReadWriteOnce]` |
| `processModels.persistence.size` | Configuration parameter for `processModels.persistence.size` | `2Gi` |
| `processModels.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
| `templates.storageDir` | Configuration parameter for `templates.storageDir` | `/data/templates` |
| `templates.persistence.enabled` | If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. | `true` |
| `templates.persistence.existingClaim` | Existing PVC (optional) | `""` |
| `templates.persistence.subPath` | Configuration parameter for `templates.persistence.subPath` | `""` |
| `templates.persistence.storageClass` | If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is set, choosing the default provisioner.  (gp2 on AWS, standard on GKE, AWS & OpenStack) | `""` |
| `templates.persistence.annotations` | Configuration parameter for `templates.persistence.annotations` | `{}` |
| `templates.persistence.labels` | Configuration parameter for `templates.persistence.labels` | `{}` |
| `templates.persistence.accessModes` | Configuration parameter for `templates.persistence.accessModes` | `[ReadWriteOnce]` |
| `templates.persistence.size` | Configuration parameter for `templates.persistence.size` | `2Gi` |
| `templates.persistence.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
| `defaultTenantId` | Configuration parameter for `defaultTenantId` | `""` |
| `backend.bpmnSpecAbsoluteDir` | Backend | `/data/process_models` |
| `backend.swUpgradeDb` | Unlike m8flow-nats-consumer (which relies on m8flow-backend having already migrated), this component's code needs the m8flow_external_form_requests table, which older backend images never migrated. Default true so it always runs its own Alembic check on startup - safe even when backend already migrated, since Alembic migrations are version-tracked and a second run just sees nothing new. | `true` |
| `backend.m8flowUpgradeDb` | Backend | `true` |
| `backend.runningInCeleryWorker` | Backend | `false` |
| `backend.celeryEnabled` | Backend | `false` |
| `backend.corsAllowOrigins` | Backend | `*` |
| `backend.encryptionLib` | Matches m8flow-backend's/m8flow-celery-worker's default - must be consistent across the whole backend-family since they decrypt data encrypted by each other. | `cryptography` |
| `backend.permissionsFilePath` | Backend | `""` |
| `backend.connectorProxyUrl` | Default matches m8flow-connector-proxy's own service/port - see the identical note in m8flow-backend's values.yaml and §6. | `http://m8flow-connector-proxy:8004` |
| `backend.urlForFrontend` | Backend | `""` |
| `backend.logLevel` | Backend | `INFO` |
| `backend.env` | Backend | `production` |
| `backend.databaseUri` | Secrets | `""` |
| `backend.spiffWorkflowDatabaseUri` | Backend | `""` |
| `backend.celeryResultBackend` | Safe defaults even though celeryEnabled is "false" here - if that's ever flipped on without also setting these, empty values silently fall back to redis://localhost:6379, which nothing listens on. See §6. | `redis://m8flow-redis:6379/0` |
| `backend.celeryBrokerUrl` | Backend | `redis://m8flow-redis:6379/0` |
| `backend.encryptionKey` | Backend | `""` |
| `keycloak.hostname` | Keycloak | `""` |
| `keycloak.url` | Keycloak | `""` |
| `keycloak.adminUser` | Keycloak | `""` |
| `keycloak.adminPassword` | Keycloak | `""` |
| `openId.clientId` | OpenID | `""` |
| `openId.clientSecretKey` | OpenID | `""` |
| `openId.serverUrl` | OpenID | `""` |
| `openId.isAuthorityForUserGroups` | OpenID | `false` |
| `nats.enabled` | NATS | `true` |
| `nats.url` | NATS | `""` |
| `nats.subject` | Read by notification_worker.py as M8FLOW_NATS_NOTIFICATIONS_SUBJECT/ _STREAM_NAME/_DURABLE_NAME - a different, worker-specific set of env var names than m8flow-nats-consumer's own M8FLOW_NATS_SUBJECT/etc (that one consumes m8flow.events.>, this one consumes m8flow.notifications.>). The script has sane defaults for all three if left empty (M8FLOW_NOTIFICATIONS / m8flow.notifications.> / m8flow-notification-worker), so these don't strictly need values. | `m8flow.notifications.>` |
| `nats.user` | NATS | `""` |
| `nats.password` | NATS | `""` |
| `nats.streamName` | NATS | `M8FLOW_NOTIFICATIONS` |
| `nats.durableName` | NATS | `m8flow-notification-worker` |
| `nats.fetchBatch` | NATS | `10` |
| `nats.fetchTimeout` | NATS | `5` |
| `nats.tokenSalt` | NATS | `""` |
| `redis.host` | Default matches the m8flow-redis chart's own release/service name. | `m8flow-redis` |
| `sqlalchemy.echo` | SQLAlchemy | `false` |
| `flask.app` | Flask | `""` |
| `flask.sessionSecretKey` | Flask | `""` |
| `minio.endpoint` | Default matches the m8flow-minio chart's own release/service name. | `http://m8flow-minio:9000` |
| `m8flow.allowMissingTenantContext` | M8flow | `false` |
| `spiffworkflow.wsgiPathPrefix` | SpiffWorkflow | `/api` |
| `spiffworkflow.authConfigs.zero.identifier` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.zero.uri` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.zero.clientId` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.zero.clientSecret` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.one.identifier` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.one.uri` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.one.internal_uri` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.one.clientId` | SpiffWorkflow | `""` |
| `spiffworkflow.authConfigs.one.clientSecret` | SpiffWorkflow | `""` |
