# m8flow-vault-provisioner

The isolated Vault tenant-identity provisioner, introduced by
[m8flow PR #358](https://github.com/AOT-Technologies/m8flow/pull/358)
(merged 2026-11-16).

## What it is

The m8flow-backend image run as a small HTTP service instead of the API:

```
python -m m8flow_backend.vault_provisioner_service
```

It listens on port 8098 and serves three routes:

| Route | Purpose |
| --- | --- |
| `GET /healthz` | Liveness. No Vault round trip. |
| `POST /v1/tenant-identities/ensure` | Create or refresh a tenant's AppRole and policy. |
| `POST /v1/tenant-identities/login` | Mint a one-use SecretID and return a tenant-scoped token. |

Both `POST` routes require `Authorization: Bearer <token>`, compared against
`M8FLOW_VAULT_PROVISIONER_API_TOKEN` in constant time.

## Why it is a separate workload

Before 2.1.x the backend held one Vault credential, the broker, which could
create and rewrite any tenant's policy and read any tenant's data. PR #358
split that in two:

| | Policy | Held by |
| --- | --- | --- |
| **Control** | `m8flow` | This chart's pod, and nothing else. |
| **Runtime** | `m8flow-runtime` | Backend, Celery worker, NATS consumer, notification worker. Can read `sys/health`. |

The application processes can no longer write Vault policies or mint SecretIDs.
They call this service and receive short-lived, tenant-scoped tokens.

**There is no fallback path.** A backend with `M8FLOW_VAULT_ENABLED=true` and no
`M8FLOW_VAULT_PROVISIONER_URL` fails every tenant secret operation with
`Vault tenant login provisioner is not configured.`

## Deliberate differences from the other m8flow charts

- **No `sharedConfigMap` and no `existingSecret`.** Every other workload chart
  loads m8flow-backend's ConfigMap and the shared application Secret. Doing that
  here would hand the one component that can rewrite every tenant's Vault policy
  the database password and the Keycloak client secret as well. This pod gets
  its settings through `extraEnvVars` and nothing else.
- **No ingress template.** The service authenticates callers with a single
  shared bearer token and hands out tenant credentials. ClusterIP only.
- **`automountServiceAccountToken: false`.** It never calls the Kubernetes API.

## Requirements

- `image.tag` **must match m8flow-backend's tag in the same namespace.** The two
  speak a private HTTP contract that ships inside the image.
- A Secret holding the control AppRole, mounted through `extraVolumes` /
  `extraVolumeMounts`, with `defaultMode: 0444` (the volume is root-owned and
  the container runs as uid 1000).
- The backend and the three workers need `M8FLOW_VAULT_PROVISIONER_URL` and
  `M8FLOW_VAULT_PROVISIONER_API_TOKEN_FILE` pointing here.

## Minimal values

```yaml
image:
  tag: "2.1.1-rc"

extraEnvVars:
  - name: M8FLOW_BACKEND_USE_UV
    value: "false"
  - name: M8FLOW_VAULT_ADDR
    value: https://vault.dev.m8flow.internal:8200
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

```bash
kubectl -n <env> exec deploy/m8flow-backend -c m8flow-backend -- \
  python -c "from m8flow_backend import config as c; print(c.vault_provisioner_url())"
```

A `None` there means that environment's tenant secrets are down.

```bash
kubectl -n <env> exec deploy/m8flow-vault-provisioner -- \
  python -c "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8098/healthz', timeout=2).read())"
```
