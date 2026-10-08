# m8flow-node-wire-proxy

m8flow's connector proxy on the node-wire runtime: next-gen's default
connector proxy. The backend sends Service Task connector calls to it
(`M8FLOW_BACKEND_CONNECTOR_PROXY_URL=http://m8flow-node-wire-proxy:6844`).

It refuses to start without `M8FLOW_CONNECTOR_PROXY_API_KEY`, and the backend
must send the same key. Both come from AWS Secrets Manager through
`m8flow-deployment/scripts/m8flow-app-secrets.py` (Secrets
`m8flow-node-wire-secrets` and `m8flow-app-secrets`).

```bash
helm upgrade --install m8flow-node-wire-proxy charts/m8flow-node-wire-proxy -n dev \
  -f ../m8flow-deployment/k8s/helm-values/dev/m8flow-node-wire-proxy.yaml
```

| Value | Description | Default |
|---|---|---|
| `image.registry` / `image.repository` | Image | ECR `m8flow-node-wire-proxy` |
| `image.tag` | Required: a released tag (X.Y.Z-rc) | `""` |
| `existingSecret` | Required: Secret holding the API key | `""` |
| `apiKeySecretKey` | Key in that Secret | `M8FLOW_CONNECTOR_PROXY_API_KEY` |
| `port` | Listen port (`CONNECTOR_PROXY_PORT`) | `6844` |
| `allowedConnectors` | `NW_ALLOWED_CONNECTORS` | all eight m8flow connectors |
| `workers` / `timeoutSeconds` | `UVICORN_WORKERS` / `NW_TIMEOUT` | `2` / `30` |
| `extraEnv` | Extra environment variables | `{}` |

Health: `GET /liveness` (no key needed), used for both probes.
