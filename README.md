# m8flow-charts

Helm charts for running m8flow on Kubernetes (EKS `m8flow-eks`). This repo
owns the app layer only:

- the platform (VPC, cluster, RDS, EFS, IAM, ECR) and each environment's
  values and secrets script live in
  [`m8flow-deployment`](https://github.com/AOT-Technologies/m8flow-deployment);
- the application source and its CI/CD (image builds, releases, deploys) live
  in [`m8flow`](https://github.com/AOT-Technologies/m8flow).

How to deploy next-gen into an environment, step by step:
[`m8flow-deployment/docs/next-gen-app-deployment.md`](https://github.com/AOT-Technologies/m8flow-deployment/blob/eks-infra/docs/next-gen-app-deployment.md).

## Two lines of the app

| Line | m8flow branch | Where it runs | Charts |
|---|---|---|---|
| **next-gen** | `main` | dev, QA, demo | backend, celery-worker, celery-flower, nats-consumer, notification-worker **2.x**; celery-beat, designer **1.x**; iam **1.1+** |
| **1.0.x** (legacy) | `main-v1` | demo, QA | the `*-1.0.0` chart releases |

The 2.x charts do not fit the 1.0.x app (they need `existingSecret` and the
next-gen configuration). Until demo and QA move to next-gen, upgrade them from
the 1.0.0 release packages, not from a checkout of `main`:

```bash
gh release download m8flow-backend-1.0.0 --repo AOT-Technologies/m8flow-charts
```

## Charts

| Chart | What it runs | Line |
|---|---|---|
| `common` | Library chart (helpers); every chart depends on it | both |
| `m8flow-iam` | Keycloak: m8flow's image (theme, realm import, mapper SPIs) | both |
| `m8flow-backend` | The API (`/v1.0`). An nginx sidecar strips `/api`, so the ALB serves it at `/api/*` and `/v1.0/*` (login callback). Runs the database migrations; its init Job ensures Keycloak's master super-admin | next-gen (2.x) |
| `m8flow-celery-worker` | Background tasks, same image as the backend | next-gen (2.x) |
| `m8flow-celery-flower` | Celery monitoring UI, same image as the backend | next-gen (2.x) |
| `m8flow-designer` | The UI, at `/` | next-gen |
| `m8flow-node-wire-proxy` | next-gen's connector proxy, on the node-wire runtime. Needs the shared connector-proxy API key | next-gen |
| `m8flow-connector-proxy` | The old Spiff connector proxy, replaced by `m8flow-node-wire-proxy` on next-gen | 1.0.x |
| `m8flow-redis`, `m8flow-minio`, `m8flow-nats`, `m8flow-nats-ui` | Shared services | both |
| `m8flow-n8n`, `m8flow-jira-mcp` | n8n and the Atlassian MCP server | both |
| `m8flow-mcp-server-service` | m8flow's MCP server. For next-gen: `mcp.m8flowApiUrl` without `/api` (the MCP adds `/v1.0`), and `existingSecret` with the `m8flow-backend` client secret | both |
| `m8flow-frontend` | The old UI, replaced by `m8flow-designer` | 1.0.x |
| `m8flow-nats-consumer` | Starts process instances from NATS events (`m8flow.events.>`), same image as the backend | next-gen (2.x) |
| `m8flow-notification-worker` | Sends the notifications the backend publishes on NATS (`m8flow.notifications.>`), same image as the backend | next-gen (2.x) |
| `m8flow-celery-beat` | Publishes the periodic timer poll so BPMN timers fire, same image as the backend. Exactly one instance | next-gen |
| `m8flow-vault-provisioner` | Holds the only Vault credential allowed to create tenant roles and policies; the backend and workers call it for tenant-scoped tokens. Same image as the backend. Required wherever Vault is enabled on 2.1.x+ | next-gen (2.1.x+) |
| `m8flow-postgresql` | Not used: environments use RDS | none |

## Images

next-gen images are on Docker Hub, in the public `m8flow` organization
(`docker.io/m8flow/m8flow-backend`, `m8flow-designer`, `m8flow-keycloak`,
`m8flow-node-wire-proxy`, `m8flow-mcp`, `m8flow-connector-proxy`), built and
pushed by the m8flow repository's **Release** workflow at `X.Y.Z-rc` tags.
They were in ECR (us-east-2) until 2026-10. A release never reuses a tag, so
the charts default to `pullPolicy: IfNotPresent`. Never re-push an existing
tag: nodes keep the image they already pulled under it.

`image.tag` has no default in the next-gen charts: an install without one
fails with a clear message instead of running an old image.
`m8flow-backend`, `m8flow-celery-worker`, `m8flow-celery-flower`,
`m8flow-nats-consumer`, `m8flow-notification-worker`, `m8flow-celery-beat` and
`m8flow-vault-provisioner`
must use
the **same** tag: they share one database and Alembic migration chain, and an
older image crash-loops once a newer one has migrated the database.
`m8flow-vault-provisioner` is in that list for a different reason: it and the
backend speak a private HTTP contract that ships inside the image.

## Configuration and secrets (next-gen)

- **Values:** one file per chart and environment in `m8flow-deployment`,
  `k8s/helm-values/<env>/`. They hold no secrets.
- **Secrets:** two Kubernetes Secrets, created from AWS Secrets Manager
  (`m8flow-<env>-app-secrets`) by `m8flow-deployment/scripts/m8flow-app-secrets.py`:
  - `m8flow-app-secrets`, read by backend, celery-worker, celery-flower,
    nats-consumer, notification-worker and celery-beat
    (`existingSecret`);
  - `m8flow-iam-secrets`, read by m8flow-iam (`auth.existingSecret`).

## Prerequisites

```bash
aws eks update-kubeconfig --region ca-central-1 --name m8flow-eks
helm dependency build charts/<chart>     # fetches `common`; after any Chart.yaml change too
```

## Install order (next-gen)

1. Shared services, if the namespace doesn't have them: `m8flow-redis`,
   `m8flow-minio`, `m8flow-nats` (`m8flow-nats-ui` optional).
2. The two Secrets (the secrets script).
3. `m8flow-iam`. Wait for "Realm configuration complete" in its log, not just
   a Running pod: the realm setup takes several minutes.
4. `m8flow-backend`.
5. `m8flow-celery-worker`, `m8flow-celery-flower`, `m8flow-nats-consumer`,
   `m8flow-notification-worker`, `m8flow-celery-beat`. The NATS two need a
   backend image that has `m8flow-nats-consumer/` (built after m8flow #245).
   `m8flow-celery-beat` publishes the timer poll the worker runs, so install
   it with the worker; exactly one instance, never scaled.
6. `m8flow-node-wire-proxy`.
7. `m8flow-designer`, last. Its ALB rule at `/` has `group.order` 100, after
   the backend (10) and Keycloak (20).

For example:

```bash
helm upgrade --install m8flow-backend charts/m8flow-backend -n dev \
  -f ../m8flow-deployment/k8s/helm-values/dev/m8flow-backend.yaml
```

## Upgrading

- **Images:** deploy a released image with the component's workflow in the
  m8flow repository (manual dispatch). It patches the image and checks
  health; in dev it also rolls back to the previous image if the check fails.
- **Charts or values:** `helm upgrade` as above. After any CD deploy, first set
  `image.tag` in the values file to the running tag, or the upgrade rolls the
  image back, and add `--force-conflicts` (Helm 4 applies server-side, and the
  CD patch owns the image field).

## Releasing a chart

A merge to `main` runs `release-charts.yaml`: every changed chart whose
`version` has no release yet is packaged and published as a GitHub Release
(`<chart>-<version>`). Bump `version` in `Chart.yaml` with every change, or the
release is skipped.
