# m8flow Jira MCP Server

m8flow Jira MCP is a third-party Model Context Protocol (MCP) server (`ghcr.io/sooperset/mcp-atlassian`) that exposes Jira Cloud capabilities as MCP tools over HTTP for m8flow's AI-agent and workflow automation tooling.

## Introduction

This chart bootstraps a `m8flow-jira-mcp` deployment on a [Kubernetes](https://kubernetes.io) cluster using the [Helm](https://helm.sh) package manager.

## Prerequisites

- Kubernetes 1.25+
- Helm 3.0+
- `common` library chart update (`helm dependency update charts/m8flow-jira-mcp`)
- Atlassian Jira Cloud instance credentials (Jira URL, User email, API token)

## Installing the Chart

1. Update dependencies:

```bash
helm dependency update charts/m8flow-jira-mcp
```

2. Fetch Jira API token (e.g., from AWS SSM Parameter Store):

```bash
JIRA_API_TOKEN=$(aws ssm get-parameter --region us-east-2 \
  --name /m8flow/qa/jira/api-token --with-decryption \
  --query 'Parameter.Value' --output text)
```

3. Deploy or upgrade the chart:

```bash
helm upgrade --install m8flow-jira-mcp charts/m8flow-jira-mcp -n demo --reuse-values \
  --set jira.url="https://aottech.atlassian.net" \
  --set jira.username="your-jira-email@example.com" \
  --set jira.apiToken="$JIRA_API_TOKEN"
```

## Resource Requests and Limits

```yaml
resources:
  limits:
    cpu: 500m
    memory: 512Mi
  requests:
    cpu: 100m
    memory: 128Mi
```

## Internal Architecture & Ingress

By default, `ingress.enabled=false`. This component is an internal cluster service called directly by in-cluster AI-agent services on port `8000` (`GET /healthz` for health checks).

## Parameters

| Parameter | Description | Default Value |
|---|---|---|
| `replicaCount` | Number of replicas | `1` |
| `image.registry` | Container registry | `ghcr.io` |
| `image.repository` | Image repository | `sooperset/mcp-atlassian` |
| `image.tag` | Image tag | `latest` |
| `jira.url` | Atlassian Jira Cloud URL | `""` (Required) |
| `jira.username` | Jira user account email | `""` (Required) |
| `jira.apiToken` | Jira API authentication token | `""` (Required) |
| `service.type` | Kubernetes service type | `ClusterIP` |
| `service.ports.http` | HTTP service port | `8000` |
| `ingress.enabled` | Enable external ingress | `false` |
