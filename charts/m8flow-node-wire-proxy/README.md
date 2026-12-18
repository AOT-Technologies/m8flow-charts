# m8flow-node-wire-proxy

![Version: 1.0.3](https://img.shields.io/badge/Version-1.0.3-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

m8flow's connector proxy on the node-wire runtime, the default in next-gen. The backend sends Service Task connector calls to it (HTTP, GitHub, n8n, SMTP, Slack, Salesforce, Stripe, Postgres), usually at `http://m8flow-node-wire-proxy:6844`.

It refuses to start without `M8FLOW_CONNECTOR_PROXY_API_KEY`, and the backend must send the same key. The key comes from the Secret named in `existingSecret` (key name in `apiKeySecretKey`).

Health: `GET /liveness`, which needs no key, is used for both probes.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-node-wire-proxy oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-node-wire-proxy \
  --version 1.0.3 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-node-wire-proxy --version 1.0.3
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-node-wire-proxy --version 1.0.3
```

Upgrade or remove it:

```console
helm upgrade m8flow-node-wire-proxy oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-node-wire-proxy --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-node-wire-proxy -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-node-wire-proxy:1.0.3 \
  --certificate-identity-regexp '^https://github.com/AOT-Technologies/m8flow-charts/\.github/workflows/release\.yaml@refs/heads/main$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Requirements

Kubernetes: `>=1.25.0-0`

## Required values

The chart refuses to render until these are set:

| Value | Why |
|-------|-----|
| `image.tag` | A released m8flow-node-wire-proxy tag (X.Y.Z-rc) |
| `existingSecret` | The Secret holding M8FLOW_CONNECTOR_PROXY_API_KEY |

## Prerequisites

- A Secret holding the connector API key, named in `existingSecret`. The backend's Secret must hold the same value.
- `image.tag` set to a released `m8flow-node-wire-proxy` tag.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity rules for the pods |
| allowedConnectors | string | `"http_generic,m8flow_github,m8flow_n8n,m8flow_smtp,m8flow_slack,m8flow_salesforce,m8flow_stripe,m8flow_postgres"` | Connectors the proxy will run (`NW_ALLOWED_CONNECTORS`) |
| apiKeySecretKey | string | `"M8FLOW_CONNECTOR_PROXY_API_KEY"` | Key in `existingSecret` that holds the API key |
| containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| existingSecret | string | `""` | Required. Secret holding the connector API key. The backend must send the same key |
| extraEnv | object | `{}` | Extra environment variables, as a map of name to value |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"m8flow/m8flow-node-wire-proxy"` | Image repository |
| image.tag | string | `""` | Required. A released m8flow-node-wire-proxy tag |
| nodeSelector | object | `{}` | Node labels the pods must be scheduled on |
| podAnnotations | object | `{}` | Annotations for the pods |
| port | int | `6844` | Listen port (`CONNECTOR_PROXY_PORT`) |
| replicaCount | int | `1` | Number of pod replicas |
| resources.limits.cpu | string | `"500m"` | CPU limit |
| resources.limits.memory | string | `"512Mi"` | Memory limit |
| resources.requests.cpu | string | `"100m"` | CPU request |
| resources.requests.memory | string | `"256Mi"` | Memory request |
| service.type | string | `"ClusterIP"` | Service type |
| timeoutSeconds | int | `30` | Connector call timeout, in seconds (`NW_TIMEOUT`) |
| tolerations | list | `[]` | Tolerations for the pods |
| workers | int | `2` | Uvicorn worker processes (`UVICORN_WORKERS`) |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
