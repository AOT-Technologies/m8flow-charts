# m8flow Backend API

m8flow Backend API is a Python REST API built on Flask and SpiffWorkflow that powers process execution, form management, BPMN/DMN workflow execution, and analytics for the m8flow platform.

## Introduction

This chart bootstraps a `m8flow-backend` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart build (`helm dependency build charts/m8flow-backend`)
- External PostgreSQL Database (AWS RDS PostgreSQL)
- Keycloak IAM (`m8flow-iam` chart installed in the same namespace)
- Redis (`m8flow-redis` chart)
- NATS (`m8flow-nats` chart)
- MinIO (`m8flow-minio` chart)
- Shared EFS persistent volumes applied (`k8s/efs-shared-volumes.yaml`)

## Installing the Chart

1. Build the chart dependencies:

```bash
helm dependency build charts/m8flow-backend
```

2. Retrieve required database, NATS, and application secrets from AWS Secrets Manager and cluster Secrets:

```bash
RDS_SECRET_ARN=$(cd ../m8flow-deployment/envs/shared && terraform output -raw rds_master_user_secret_arn)
RDS_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$RDS_SECRET_ARN" \
  --region ca-central-1 --query SecretString --output text | python3 -c "import json,sys; print(json.load(sys.stdin)['password'])")
RDS_PW_ENC=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$RDS_PASSWORD''', safe=''))")

NATS_USER=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_USER}' | base64 -d)
NATS_PASS=$(kubectl get secret m8flow-nats -n demo -o jsonpath='{.data.M8FLOW_NATS_PASSWORD}' | base64 -d)

# Fetch application secrets (ENCRYPTION_KEY, SESSION_KEY, OIDC_CLIENT_SECRET) from Secrets Manager
```

3. Deploy or upgrade the chart with the release name `m8flow-backend`:

```bash
helm upgrade --install m8flow-backend charts/m8flow-backend -n demo --reuse-values \
  --set backend.databaseUri="postgresql://postgres:${RDS_PW_ENC}@m8flow-postgres.ccizdidwz3tj.ca-central-1.rds.amazonaws.com:5432/m8flow" \
  --set backend.bpmnSpecAbsoluteDir="/app/process_models" \
  --set backend.encryptionKey="$ENCRYPTION_KEY" \
  --set backend.openIdClientId="m8flow-backend" \
  --set backend.openIdClientSecretKey="$OIDC_CLIENT_SECRET" \
  --set backend.openIdServerUrl="https://demo.m8flow.ai/realms/m8flow" \
  --set backend.urlForFrontend="https://demo.m8flow.ai" \
  --set flask.sessionSecretKey="$SESSION_KEY" \
  --set keycloak.url="https://demo.m8flow.ai" \
  --set keycloak.hostname="https://demo.m8flow.ai" \
  --set nats.enabled=true \
  --set nats.url="nats://${NATS_USER}:${NATS_PASS}@m8flow-nats:4222" \
  --set publicBaseUrl="https://demo.m8flow.ai" \
  --set spiffworkflow.backendUrl="https://demo.m8flow.ai" \
  --set spiffworkflow.authConfigs.zero.clientId="m8flow-backend" \
  --set spiffworkflow.authConfigs.zero.uri="https://demo.m8flow.ai/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.internalUri="http://m8flow-iam:6842/realms/m8flow" \
  --set spiffworkflow.authConfigs.zero.clientSecret="$OIDC_CLIENT_SECRET" \
  --set spiffworkflow.authConfigs.one.uri="https://demo.m8flow.ai/realms/master" \
  --set spiffworkflow.authConfigs.one.internalUri="http://m8flow-iam:6842/realms/master" \
  --set-string spiffworkflow.authConfigs.zero.label="M8Flow Realm" \
  --set-string spiffworkflow.authConfigs.one.label="Master" \
  --set ingress.ingressClassName=alb \
  --set ingress.hostname="demo.m8flow.ai" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/scheme"=internet-facing \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/target-type"=ip \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/certificate-arn"="$CERT_ARN" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/ssl-redirect"="443" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/listen-ports"='[{"HTTP":80}\,{"HTTPS":443}]' \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.name"="m8flow-demo" \
  --set-string ingress.annotations."alb\.ingress\.kubernetes\.io/group\.order"="10" \
  --set processModels.persistence.enabled=true \
  --set processModels.persistence.existingClaim=m8flow-demo-process-models \
  --set templates.persistence.enabled=true \
  --set templates.persistence.existingClaim=m8flow-demo-templates
```

## Resource Requests and Limits

The chart allows setting resource requests and limits inside the `resources` value:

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

`m8flow-backend` requires persistent storage for uploaded BPMN process models and email/form templates:

- **Process Models**: Mounted at `/app/process_models` (bound to static EFS PVC `m8flow-demo-process-models`).
- **Templates**: Mounted at `/app/templates` (bound to static EFS PVC `m8flow-demo-templates`).

Both volumes are shared with worker pods (`m8flow-celery-worker`, `m8flow-nats-consumer`, `m8flow-notification-worker`).

## Ingress & Route Configuration

When `ingress.enabled=true`, the backend API is exposed under path `/api/*`:

- **Path**: `/api/*`
- **Port**: 8000 (via nginx sidecar on port 8000)
- **ALB Ingress Group**: Shared ALB (`m8flow-demo`), group order `10`

## Tenant Sync Hook Job

This chart includes an automated post-install/post-upgrade Helm hook Job (`tenantSync.enabled=true`) that synchronizes the seeded `m8flow_tenant` table row in PostgreSQL with Keycloak's generated Organization UUID to ensure seamless OAuth authentication.

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Configuration parameter for `replicaCount` | `1` |
| `tenantSync.enabled` | Run a post-install/post-upgrade Job that syncs the seeded | `true` |
| `masterAdminClientSync.enabled` | Run a post-install/post-upgrade Job that | `true` |
| `image.registry` | Configuration parameter for `image.registry` | `docker.io` |
| `image.repository` | Configuration parameter for `image.repository` | `m8flow/m8flow-backend` |
| `image.pullPolicy` | Configuration parameter for `image.pullPolicy` | `Always` |
| `image.tag` | Overrides the image tag whose default is the chart appVersion. MUST match the tag used by every other m8flow-backend-image consumer (m8flow-nats-consumer, m8flow-celery-worker, m8flow-celery-flower, m8flow-notification-worker) — they all run Alembic migrations against the same database/migration chain, so a mismatched tag here means the newest one to run its migration step advances `alembic_version` past what an older tag's migration scripts recognize, and it crash-loops with "Can't locate revision identified by '<rev>'" on next restart. | `1.0.6-rc` |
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
| `terminationGracePeriodSeconds` | In seconds, time the given to the m8flow-backend pod needs to terminate gracefully | `""` |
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
| `podLabels` | Extra labels for m8flow-backend pods | `{}` |
| `podAffinityPreset` | Pod affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `podAntiAffinityPreset` | Pod anti-affinity preset. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `soft` |
| `nodeAffinityPreset.type` | Node affinity preset type. Ignored if `affinity` is set. Allowed values: `soft` or `hard` | `""` |
| `nodeAffinityPreset.key` | Node label key to match. Ignored if `affinity` is set. | `""` |
| `nodeAffinityPreset.values` | Node label values to match. Ignored if `affinity` is set. | `[]` |
| `podSecurityContext.enabled` | Enabled m8flow-backend pods' Security Context | `false` |
| `podSecurityContext.fsGroupChangePolicy` | Set filesystem group change policy | `Always` |
| `podSecurityContext.sysctls` | Set kernel settings using the sysctl interface | `[]` |
| `podSecurityContext.supplementalGroups` | Set filesystem extra groups | `[]` |
| `podSecurityContext.fsGroup` | Set m8flow-backend pod's Security Context fsGroup | `1001` |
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
| `lifecycleHooks` | For the m8flow-backend container(s) to automate configuration before or after startup | `{}` |
| `automountServiceAccountToken` | Mount Service Account token in pod | `true` |
| `extraEnvVars` | Extra environment variables to be set on formsflow api container | `[{name: M8FLOW_BACKEND_USE_UV, value: 'false'}]` |
| `extraEnvVarsCM` | Name of existing ConfigMap containing extra env vars | `""` |
| `extraVolumes` | Array to add extra volumes (evaluated as a template) | `{}` |
| `extraVolumeMounts` | Array to add extra mounts (normally used with extraVolumes, evaluated as a template) | `{}` |
| `sidecars` | Sidecars configuration | `{}` |
| `ExtraContainer.image.registry` | Nginx configuration for sidecar | `docker.io` |
| `ExtraContainer.image.repository` | Nginx configuration for sidecar | `nginxinc/nginx-unprivileged` |
| `ExtraContainer.image.pullPolicy` | Nginx configuration for sidecar | `Always` |
| `ExtraContainer.image.tag` | Nginx configuration for sidecar | `latest` |
| `existingSecret` | Configuration parameter for `existingSecret` | `""` |
| `updateStrategy.type` | Set up update strategy for m8flow-backend installation. | `RollingUpdate` |
| `updateStrategy.rollingUpdate.maxSurge` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `updateStrategy.rollingUpdate.maxUnavailable` | Set to Recreate if you use persistent volume that cannot be mounted by more than one pods to make sure the pods is destroyed first. | `25%` |
| `ingress.enabled` | Enable ingress record generation for m8flow-backend | `true` |
| `ingress.ingressClassName` | IngressClass that will be be used to implement the Ingress (Kubernetes 1.18+) | `""` |
| `ingress.pathType` | Ingress path type | `ImplementationSpecific` |
| `ingress.apiVersion` | Force Ingress API version (automatically detected if not set) | `""` |
| `ingress.controller` | The ingress controller type. Currently supports `default` and `gce` | `default` |
| `ingress.hostname` | Default host for the ingress record (evaluated as template) | `m8flow-backend.local` |
| `ingress.path` | [string] Default path for the ingress record (evaluated as template) | `/api/*` |
| `ingress.servicePort` | Backend service port to use | `8080` |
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
| `service.ports` | [array] m8flow-backend service ports (evaluated as a template) | `[{name: http, port: 8000, protocol: TCP, targetPort: http}, {name: nginx, port: 8080,     protocol: TCP, targetPort: 8080}]` |
| `service.loadBalancerIP` | LoadBalancerIP if service type is `LoadBalancer` | `""` |
| `service.loadBalancerSourceRanges` | Addresses that are allowed when service is LoadBalancer | `[]` |
| `service.externalTrafficPolicy` | External traffic policy, configure to Local to preserve client source IP when using an external loadBalancer | `""` |
| `service.clusterIP` | Static clusterIP or None for headless services | `""` |
| `service.annotations` | Annotations for m8flow-backend service | `{}` |
| `service.sessionAffinity` | Session Affinity for Kubernetes service, can be "None" or "ClientIP" | `None` |
| `service.sessionAffinityConfig` | Additional settings for the sessionAffinity | `{}` |
| `service.headless.annotations` | Annotations for the headless service. | `{}` |
| `configuration` | Configuration parameter for `configuration` | `[]` |
| `maxSizePayload` | Configuration parameter for `maxSizePayload` | `50M` |
| `containerPorts.http` | Configuration parameter for `containerPorts.http` | `8000` |
| `autoscaling.enabled` | Enable autoscaling for m8flow-backend | `false` |
| `autoscaling.minReplicas` | Minimum number of m8flow-backend replicas | `1` |
| `autoscaling.maxReplicas` | Maximum number of m8flow-backend replicas | `11` |
| `autoscaling.targetCPU` | Target CPU utilization percentage | `""` |
| `autoscaling.targetMemory` | Target Memory utilization percentage | `""` |
| `autoscaling.behavior.scaleUp.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling up | `120` |
| `autoscaling.behavior.scaleUp.selectPolicy` | The priority of policies that the autoscaler will apply when scaling up | `Max` |
| `autoscaling.behavior.scaleUp.policies` | [array] HPA scaling policies when scaling up | `[]` |
| `autoscaling.behavior.scaleDown.stabilizationWindowSeconds` | The number of seconds for which past recommendations should be considered while scaling down | `300` |
| `autoscaling.behavior.scaleDown.selectPolicy` | The priority of policies that the autoscaler will apply when scaling down | `Max` |
| `autoscaling.behavior.scaleDown.policies` | [array] HPA scaling policies when scaling down | `[{periodSeconds: 300, type: Pods, value: 1}]` |
| `database.uri` | Configuration parameter for `database.uri` | `""` |
| `database.upgradeDb` | Configuration parameter for `database.upgradeDb` | `true` |
| `ExternalDatabase.ExistingDatabaseNameKey` | Configuration parameter for `ExternalDatabase.ExistingDatabaseNameKey` | `""` |
| `ExternalDatabase.ExistingDatabaseUserNameKey` | Configuration parameter for `ExternalDatabase.ExistingDatabaseUserNameKey` | `""` |
| `ExternalDatabase.ExistingDatabasePasswordKey` | Configuration parameter for `ExternalDatabase.ExistingDatabasePasswordKey` | `""` |
| `ExternalDatabase.ExistingDatabaseHostKey` | Configuration parameter for `ExternalDatabase.ExistingDatabaseHostKey` | `""` |
| `ExternalDatabase.ExistingDatabasePortKey` | Configuration parameter for `ExternalDatabase.ExistingDatabasePortKey` | `""` |
| `ExternalDatabase.ExistingSecretName` | Configuration parameter for `ExternalDatabase.ExistingSecretName` | `""` |
| `ExternalDatabase.ExistingConfigmapName` | Configuration parameter for `ExternalDatabase.ExistingConfigmapName` | `""` |
| `processModels.persistence.enabled` | If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. | `true` |
| `processModels.persistence.existingClaim` | Existing PVC (optional) | `""` |
| `processModels.persistence.subPath` | Configuration parameter for `processModels.persistence.subPath` | `""` |
| `processModels.persistence.storageClass` | If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is set, choosing the default provisioner.  (gp2 on AWS, standard on GKE, AWS & OpenStack) | `""` |
| `processModels.persistence.annotations` | Configuration parameter for `processModels.persistence.annotations` | `{}` |
| `processModels.persistence.labels` | Configuration parameter for `processModels.persistence.labels` | `{}` |
| `processModels.persistence.accessModes` | Configuration parameter for `processModels.persistence.accessModes` | `[ReadWriteOnce]` |
| `processModels.persistence.size` | Configuration parameter for `processModels.persistence.size` | `2Gi` |
| `processModels.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
| `templates.storageDir` | Configuration parameter for `templates.storageDir` | `/app/templates` |
| `templates.loadSampleTemplates` | Loads the app's bundled sample template ZIPs into the DB on startup (idempotent - skips any that already exist). Never wired into this chart at all before now, so the Template Gallery was empty on every install despite the app shipping 7 real sample templates - matches the app's own sample.env default (M8FLOW_LOAD_SAMPLE_TEMPLATES=true). See §6. | `true` |
| `templates.persistence.enabled` | If enabled, nodes are using Persistent Volume Claims If disabled, an emptyDir volume is used. This is not recommended. | `true` |
| `templates.persistence.existingClaim` | Existing PVC (optional) | `""` |
| `templates.persistence.subPath` | Enable persistence using Persistent Volume Claims | `""` |
| `templates.persistence.storageClass` | If defined, storageClassName: <storageClass> If set to "-", storageClassName: "", which disables dynamic provisioning If undefined (the default) or set to null, no storageClassName spec is set, choosing the default provisioner.  (gp2 on AWS, standard on GKE, AWS & OpenStack) | `""` |
| `templates.persistence.annotations` | Enable persistence using Persistent Volume Claims | `{}` |
| `templates.persistence.labels` | Enable persistence using Persistent Volume Claims | `{}` |
| `templates.persistence.accessModes` | Enable persistence using Persistent Volume Claims | `[ReadWriteOnce]` |
| `templates.persistence.size` | Enable persistence using Persistent Volume Claims | `2Gi` |
| `templates.persistence.selector` | Https://kubernetes.io/docs/concepts/storage/persistent-volumes/#selector | `{}` |
| `defaultTenantId` | Configuration parameter for `defaultTenantId` | `default` |
| `allowMissingTenantContext` | Configuration parameter for `allowMissingTenantContext` | `false` |
| `preferredUrlScheme` | Configuration parameter for `preferredUrlScheme` | `https` |
| `forwardedAllowIps` | Configuration parameter for `forwardedAllowIps` | `*` |
| `publicBaseUrl` | Configuration parameter for `publicBaseUrl` | `""` |
| `backend.databaseUri` | Configuration parameter for `backend.databaseUri` | `""` |
| `backend.connectorProxyUrl` | Default matches the m8flow-connector-proxy chart's own service/port (8004, not 6844 - a stale/wrong port previously hardcoded in a sibling chart's default, see §6). Empty here (rather than a safe default) silently degrades to "No connectors are available" in the UI - ServiceTaskService swallows the connection failure and returns an empty list, not an error. | `http://m8flow-connector-proxy:8004` |
| `backend.openIdServerUrl` | Configuration parameter for `backend.openIdServerUrl` | `""` |
| `backend.openIdClientId` | Configuration parameter for `backend.openIdClientId` | `""` |
| `backend.openIdClientSecretKey` | Configuration parameter for `backend.openIdClientSecretKey` | `""` |
| `backend.openIdIsAuthorityForUserGroups` | Configuration parameter for `backend.openIdIsAuthorityForUserGroups` | `true` |
| `backend.celeryEnabled` | Configuration parameter for `backend.celeryEnabled` | `true` |
| `backend.celeryBrokerUrl` | Empty here means the Celery client library falls back to its own default (redis://localhost:6379), which nothing listens on in this cluster - surfaces as "OperationalError: Error 111 connecting to localhost:6379" the moment a process is actually started, not at deploy/health-check time. | `redis://m8flow-redis:6379/0` |
| `backend.celeryResultBackend` | Configuration parameter for `backend.celeryResultBackend` | `redis://m8flow-redis:6379/0` |
| `backend.runningInCeleryWorker` | Configuration parameter for `backend.runningInCeleryWorker` | `false` |
| `backend.corsAllowOrigins` | Configuration parameter for `backend.corsAllowOrigins` | `""` |
| `backend.encryptionLib` | Configuration parameter for `backend.encryptionLib` | `cryptography` |
| `backend.encryptionKey` | Configuration parameter for `backend.encryptionKey` | `""` |
| `backend.permissionsFileAbsolutePath` | Configuration parameter for `backend.permissionsFileAbsolutePath` | `""` |
| `backend.urlForFrontend` | Configuration parameter for `backend.urlForFrontend` | `""` |
| `backend.logLevel` | Configuration parameter for `backend.logLevel` | `INFO` |
| `backend.env` | Configuration parameter for `backend.env` | `production` |
| `backend.upgradeDb` | Configuration parameter for `backend.upgradeDb` | `true` |
| `backend.bpmnSpecAbsoluteDir` | Configuration parameter for `backend.bpmnSpecAbsoluteDir` | `/app/process_models` |
| `backend.port` | Configuration parameter for `backend.port` | `8000` |
| `backend.runBackgroundSchedulerInCreateApp` | Configuration parameter for `backend.runBackgroundSchedulerInCreateApp` | `true` |
| `keycloak.url` | Configuration parameter for `keycloak.url` | `""` |
| `keycloak.hostname` | Configuration parameter for `keycloak.hostname` | `""` |
| `keycloak.adminUser` | Configuration parameter for `keycloak.adminUser` | `""` |
| `keycloak.adminPassword` | Configuration parameter for `keycloak.adminPassword` | `""` |
| `keycloak.superAdminUser` | The master-realm "Platform admin sign in" account (not the Keycloak bootstrap admin above) - auto-detected from m8flow-iam's own Secret the same way adminUser/adminPassword are, if not set explicitly. Used only by masterAdminClientSync to grant this account the app's own "super-admin" realm role (see docs/operations-guide.md §6) - never used for login itself. | `""` |
| `redis.host` | Default matches the m8flow-redis chart's own release/service name in this repo's standard deployment order - override only if you installed it under a different release name. | `m8flow-redis` |
| `nats.enabled` | Configuration parameter for `nats.enabled` | `true` |
| `nats.url` | Configuration parameter for `nats.url` | `""` |
| `nats.tokenSalt` | Configuration parameter for `nats.tokenSalt` | `""` |
| `sqlalchemy.echo` | Configuration parameter for `sqlalchemy.echo` | `false` |
| `flask.app` | Configuration parameter for `flask.app` | `app` |
| `flask.sessionSecretKey` | Configuration parameter for `flask.sessionSecretKey` | `""` |
| `minio.endpoint` | Default matches the m8flow-minio chart's own release/service name in this repo's standard deployment order ("minio" does not exist and silently fails all attachment/template storage calls). | `http://m8flow-minio:9000` |
| `spiffworkflow.backendUrl` | Configuration parameter for `spiffworkflow.backendUrl` | `""` |
| `spiffworkflow.wsgiPathPrefix` | Configuration parameter for `spiffworkflow.wsgiPathPrefix` | `/api` |
| `spiffworkflow.proxyCountForProxyFix` | Configuration parameter for `spiffworkflow.proxyCountForProxyFix` | `1` |
| `spiffworkflow.authConfigs.zero.identifier` | Configuration parameter for `spiffworkflow.authConfigs.zero.identifier` | `m8flow` |
| `spiffworkflow.authConfigs.zero.label` | Display label only (SPIFFWORKFLOW_BACKEND_AUTH_CONFIGS__0__label) - was missing from this chart entirely, per the app's own sample.env. | `M8Flow Realm` |
| `spiffworkflow.authConfigs.zero.uri` | Configuration parameter for `spiffworkflow.authConfigs.zero.uri` | `""` |
| `spiffworkflow.authConfigs.zero.internalUri` | Configuration parameter for `spiffworkflow.authConfigs.zero.internalUri` | `""` |
| `spiffworkflow.authConfigs.zero.clientId` | Configuration parameter for `spiffworkflow.authConfigs.zero.clientId` | `""` |
| `spiffworkflow.authConfigs.zero.clientSecret` | Configuration parameter for `spiffworkflow.authConfigs.zero.clientSecret` | `""` |
| `spiffworkflow.authConfigs.one.identifier` | Configuration parameter for `spiffworkflow.authConfigs.one.identifier` | `master` |
| `spiffworkflow.authConfigs.one.label` | Same as zero.label above. | `Master` |
| `spiffworkflow.authConfigs.one.uri` | Configuration parameter for `spiffworkflow.authConfigs.one.uri` | `""` |
| `spiffworkflow.authConfigs.one.internalUri` | Configuration parameter for `spiffworkflow.authConfigs.one.internalUri` | `""` |
| `spiffworkflow.authConfigs.one.clientId` | NOT "admin-cli" (Keycloak's built-in CLI client) - that client has no redirectUris configured at all, so the browser-based "Platform admin sign in" flow (an authorization-code redirect, not a CLI token grant) fails with "Invalid parameter: redirect_uri". This value must instead match a real, confidential client that actually exists in the master realm with this environment's domain in its redirectUris - the masterAdminClientSync Job (below) creates/maintains exactly that client under this same clientId. Don't change one without the other. | `m8flow-backend` |
| `spiffworkflow.authConfigs.one.clientSecret` | Auto-generated and preserved via common.secrets.passwords.manage in secrets.yaml (same pattern as celery-flower's basic-auth password) - this is a *different* Keycloak client object than the m8flow-realm one authConfigs.zero uses (same clientId string, different realm), so it needs its own independent secret, not backend.openIdClientSecretKey. | `""` |
