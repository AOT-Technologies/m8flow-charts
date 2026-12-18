# m8flow-vault-provisioner

![Version: 1.0.2](https://img.shields.io/badge/Version-1.0.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

The isolated Vault tenant-identity provisioner, introduced by [m8flow PR #358](https://github.com/AOT-Technologies/m8flow/pull/358).

It is the `m8flow-backend` image run as a small HTTP service instead of the API (`python -m m8flow_backend.vault_provisioner_service`). It listens on port 8098 and serves three routes:

| Route | Purpose |
| --- | --- |
| `GET /healthz` | Liveness. No Vault round trip. |
| `POST /v1/tenant-identities/ensure` | Create or refresh a tenant's AppRole and policy. |
| `POST /v1/tenant-identities/login` | Mint a one-use SecretID and return a tenant-scoped token. |

Both `POST` routes require `Authorization: Bearer <token>`, compared against `M8FLOW_VAULT_PROVISIONER_API_TOKEN` in constant time.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-vault-provisioner oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-vault-provisioner \
  --version 1.0.2 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-vault-provisioner --version 1.0.2
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-vault-provisioner --version 1.0.2
```

Upgrade or remove it:

```console
helm upgrade m8flow-vault-provisioner oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-vault-provisioner --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-vault-provisioner -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-vault-provisioner:1.0.2 \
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

## Why it is a separate workload

The backend used to hold one Vault credential, the broker, which could create and rewrite any tenant's policy and read any tenant's data. PR #358 split that in two:

| | Policy | Held by |
| --- | --- | --- |
| **Control** | `m8flow` | This chart's pod, and nothing else. |
| **Runtime** | `m8flow-runtime` | Backend, Celery worker, NATS consumer, notification worker. Can read `sys/health`. |

The application processes can no longer write Vault policies or mint SecretIDs. They call this service and receive short-lived, tenant-scoped tokens.

**There is no fallback path.** A backend with `M8FLOW_VAULT_ENABLED=true` and no `M8FLOW_VAULT_PROVISIONER_URL` fails every tenant secret operation with `Vault tenant login provisioner is not configured.`

## Deliberate differences from the other m8flow charts

- **No `sharedConfigMap` and no `existingSecret`.** Every other workload chart loads m8flow-backend's ConfigMap and the shared application Secret. Doing that here would hand the one component that can rewrite every tenant's Vault policy the database password and the Keycloak client secret as well. This pod gets its settings through `extraEnvVars` and nothing else.
- **No ingress template.** The service authenticates callers with a single shared bearer token and hands out tenant credentials. ClusterIP only.
- **`automountServiceAccountToken: false`.** It never calls the Kubernetes API.

## Prerequisites

- `image.tag` **must match m8flow-backend's tag in the same namespace.** The two speak a private HTTP contract that ships inside the image.
- A Secret holding the control AppRole, mounted through `extraVolumes` / `extraVolumeMounts`, with `defaultMode: 0444` (the volume is root-owned and the container runs as uid 1000).
- The backend and the three workers need `M8FLOW_VAULT_PROVISIONER_URL` and `M8FLOW_VAULT_PROVISIONER_API_TOKEN_FILE` pointing here.

## Minimal values

```yaml
image:
  tag: "<the backend's tag>"

extraEnvVars:
  - name: M8FLOW_BACKEND_USE_UV
    value: "false"
  - name: M8FLOW_VAULT_ADDR
    value: https://vault.example.internal:8200
  - name: M8FLOW_VAULT_CACERT
    value: /vault/ca.crt
  - name: M8FLOW_VAULT_ROLE_ID_FILE
    value: /vault/role-id
  - name: M8FLOW_VAULT_SECRET_ID_FILE
    value: /vault/secret-id
  - name: M8FLOW_VAULT_PROVISIONER_API_TOKEN_FILE
    value: /vault/provisioner-api-token
  - name: M8FLOW_VAULT_PROVISIONER_HOST
    value: "0.0.0.0"
  - name: M8FLOW_VAULT_PROVISIONER_PORT
    value: "8098"

extraVolumes:
  - name: vault-provisioner-creds
    secret:
      secretName: m8flow-vault-provisioner
      defaultMode: 0444
extraVolumeMounts:
  - name: vault-provisioner-creds
    mountPath: /vault
    readOnly: true
```

## Checking it

```console
kubectl -n <namespace> exec deploy/m8flow-backend -c m8flow-backend -- \
  python -c "from m8flow_backend import config as c; print(c.vault_provisioner_url())"
```

A `None` there means that environment's tenant secrets are down.

```console
kubectl -n <namespace> exec deploy/m8flow-vault-provisioner -- \
  python -c "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8098/healthz', timeout=2).read())"
```

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity rules for the pods |
| args | list | `[]` | Override default container args. |
| automountServiceAccountToken | bool | `false` | The provisioner never calls the Kubernetes API. |
| command | list | `["python","-m","m8flow_backend.vault_provisioner_service"]` | The provisioner entry point. Not the backend entrypoint script: this process must not run migrations, Celery or the web server. |
| commonAnnotations | object | `{}` | Annotations added to every object the chart creates |
| commonLabels | object | `{}` | / commonAnnotations Added to every rendered object. |
| containerPorts.http | int | `8098` | Port the provisioner listens on. Keep in step with M8FLOW_VAULT_PROVISIONER_PORT in extraEnvVars. |
| containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| containerSecurityContext.enabled | bool | `true` | Apply the container security context |
| containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| containerSecurityContext.runAsGroup | int | `1000` | Group ID the container runs as |
| containerSecurityContext.runAsNonRoot | bool | `true` | Require the container to run as a non-root user |
| containerSecurityContext.runAsUser | int | `1000` | User ID the container runs as |
| containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| customLivenessProbe | object | `{}` | / customReadinessProbe Replace the probes wholesale. |
| customReadinessProbe | object | `{}` | Custom readiness probe. Replaces the default one |
| diagnosticMode | object | `{"args":["infinity"],"command":["sleep"],"enabled":false}` | Replace command and args to keep the pod alive for debugging. Never leave this on: it stops the provisioner serving. |
| extraEnvVars | list | `[{"name":"M8FLOW_BACKEND_USE_UV","value":"false"}]` | Vault settings for this pod. REQUIRED: there is no sharedConfigMap and no existingSecret in this chart (see the note at the top of templates/deployment.yaml), so everything the process needs is set here. |
| extraEnvVarsCM | string | `""` | Optional ConfigMap of extra env vars. Intentionally no extraEnvVarsSecret: credentials belong on a mounted volume, not in env. |
| extraVolumeMounts | list | `[]` | Where extraVolumes are mounted in the container, for example /vault. |
| extraVolumes | list | `[]` | The Vault credential files. Mount the Secret holding the CONTROL AppRole here (with extraVolumeMounts), and nowhere else in the namespace. |
| fullnameOverride | string | `""` | Override the full object name |
| hostAliases | list | `[]` | / affinity / nodeSelector / tolerations / priorityClassName Standard scheduling controls. |
| image.digest | string | `""` | Pin by digest instead of tag, if preferred. |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.pullSecrets | list | `[]` | Secrets for pulling from a private registry. |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"m8flow/m8flow-backend"` | Image repository |
| image.tag | string | `""` | Required. MUST match m8flow-backend's tag in the same namespace: the provisioner and the backend speak a private HTTP contract that ships inside the image, and running them on different releases is not supported. |
| livenessProbe | object | `{"enabled":true,"failureThreshold":3,"initialDelaySeconds":15,"periodSeconds":20,"successThreshold":1,"timeoutSeconds":5}` | / readinessProbe /healthz needs no Vault round trip, so the pod stays ready while Vault is briefly unreachable; the backend's own fail-closed behaviour is what reports a Vault outage. |
| nameOverride | string | `""` | / fullnameOverride Standard Helm name overrides. |
| nodeSelector | object | `{}` | Node labels the pods must be scheduled on |
| podAnnotations | object | `{}` | Annotations for the pods |
| podLabels | object | `{}` | / podAnnotations Added to the pod only. |
| podSecurityContext | object | `{"enabled":true,"fsGroup":1000}` | / containerSecurityContext Run unprivileged. |
| priorityClassName | string | `""` | Priority class for the pods |
| readinessProbe.enabled | bool | `true` | Enable the probe |
| readinessProbe.failureThreshold | int | `3` | Consecutive failures before the probe is considered failed |
| readinessProbe.initialDelaySeconds | int | `5` | Seconds after the container starts before the first probe |
| readinessProbe.periodSeconds | int | `10` | Seconds between probes |
| readinessProbe.successThreshold | int | `1` | Consecutive successes before the probe is considered passed |
| readinessProbe.timeoutSeconds | int | `3` | Seconds before a probe times out |
| replicaCount | int | `1` | Number of replicas. |
| resources | object | `{"limits":{"cpu":"300m","memory":"512Mi"},"requests":{"cpu":"50m","memory":"192Mi"}}` | Explicit requests and limits. A small control-plane process doing short, infrequent calls. |
| resourcesPreset | string | `"none"` | Used only when resources is empty. |
| service.annotations | object | `{}` | Additional service annotations. |
| service.clusterIP | string | `""` | Static clusterIP, or None for a headless service. |
| service.port | int | `8098` | Service port. The backend's M8FLOW_VAULT_PROVISIONER_URL must point here. |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| tolerations | list | `[]` | Tolerations for the pods |
| updateStrategy | object | `{"type":"RollingUpdate"}` | Rolling is fine: the service is stateless, and the backend retries a failed provisioner call. |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
