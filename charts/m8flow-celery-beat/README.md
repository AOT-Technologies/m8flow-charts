# m8flow-celery-beat

![Version: 1.0.2](https://img.shields.io/badge/Version-1.0.2-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.0.0](https://img.shields.io/badge/AppVersion-2.0.0-informational?style=flat-square)

Publishes the periodic timer poll. Beat sends `m8flow_backend.scheduler.poll_due_task` to the Celery queue every `M8FLOW_SCHEDULER_POLL_SECONDS` (10 by default); `m8flow-celery-worker` runs it and starts whatever BPMN timers are due.

Without Beat the task is registered on the worker but nothing ever publishes it, so timer events never fire. Celery Beat is the only scheduler in next-gen.

Beat runs the `m8flow-backend` image with a different command. It publishes only: it executes no task, serves no traffic and never migrates the database. There is deliberately no Service, no Ingress and no HPA.

## Installing the chart

Charts are published as OCI artifacts to GitHub Container Registry. No `helm repo add` is needed.

```console
helm install m8flow-celery-beat oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-celery-beat \
  --version 1.0.2 \
  --namespace <namespace> \
  --values values.yaml
```

Look at the chart before installing it:

```console
helm show readme oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-celery-beat --version 1.0.2
helm show values oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-celery-beat --version 1.0.2
```

Upgrade or remove it:

```console
helm upgrade m8flow-celery-beat oci://ghcr.io/aot-technologies/m8flow-charts/m8flow-celery-beat --version <new-version> -n <namespace> -f values.yaml
helm uninstall m8flow-celery-beat -n <namespace>
```

Charts are signed with [cosign](https://docs.sigstore.dev/) (keyless). To verify one before you use it:

```console
cosign verify ghcr.io/aot-technologies/m8flow-charts/m8flow-celery-beat:1.0.2 \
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
| `existingSecret` | The same Secret as m8flow-backend's (created from AWS Secrets Manager) |

## Exactly one instance

Every Beat publishes the same poll, so two of them double every timer poll.

- `replicaCount` must stay `1`; `templates/deployment.yaml` refuses any other value.
- The update strategy is `Recreate`, because a rolling update would run the old and new Beat together for the overlap.
- Never add an HPA.

## Prerequisites

- `m8flow-backend` installed in the namespace (its ConfigMap is loaded first).
- `m8flow-celery-worker` running, or nothing executes the published poll.
- `m8flow-redis` running: the Celery broker.
- The Secret named in `existingSecret`, the same one the backend uses.
- `image.tag` set to the tag `m8flow-backend` runs. Beat imports the backend's Celery app, so deploy it with the backend, never on its own.

## Configuration

Environment variables come from three places. For a key set in more than one, the last wins:

1. `sharedConfigMap` (default `m8flow-backend`): the backend's settings.
2. This chart's `config`: settings specific to this workload.
3. `existingSecret`: database, broker and other credentials.

The container command sets up the same environment as the backend's `bin/run_m8flow_celery_worker.sh` before starting Beat, because that script has `worker` and `flower` modes but no `beat` mode.

## Checking it

```console
kubectl logs -n <namespace> deploy/m8flow-celery-beat | grep -i "Scheduler: Sending due task"
kubectl logs -n <namespace> deploy/m8flow-celery-worker | grep -c poll_due_task
```

Beat logs a line per poll, and the worker logs each execution. In the app, a process with a timer should advance once the timer is due.

## Parameters

Every value the chart accepts, generated from the comments in [`values.yaml`](values.yaml).

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity rules for the pods |
| args | list | `[]` | Override the container arguments |
| automountServiceAccountToken | bool | `true` | Mount the ServiceAccount token in the pods. Keep false unless the app calls the Kubernetes API |
| command | list | `["bash","-c","set -euo pipefail\ncd /app\nexport PYTHONPATH=\"/app:/app/m8flow-backend/src:/app/m8flow-telemetry/src${PYTHONPATH:+:$PYTHONPATH}\"\n# The packaged backend still reads some SPIFFWORKFLOW_* names. Mirror the\n# ones run_m8flow_celery_worker.sh sets, so Beat loads the same config.\nexport SPIFFWORKFLOW_BACKEND_DATABASE_URI=\"${M8FLOW_BACKEND_DATABASE_URI:-}\"\nexport SPIFFWORKFLOW_BACKEND_BPMN_SPEC_ABSOLUTE_DIR=\"${M8FLOW_BACKEND_BPMN_SPEC_ABSOLUTE_DIR:-}\"\nexport M8FLOW_BACKEND_CELERY_ENABLED=true\nexport SPIFFWORKFLOW_BACKEND_CELERY_ENABLED=true\n# Beat publishes only: it runs no task, no in-process scheduler and no\n# migration. Only the API container migrates the database.\nexport M8FLOW_BACKEND_RUNNING_IN_CELERY_WORKER=false\nexport SPIFFWORKFLOW_BACKEND_RUNNING_IN_CELERY_WORKER=false\nexport M8FLOW_BACKEND_RUN_BACKGROUND_SCHEDULER_IN_CREATE_APP=false\nexport SPIFFWORKFLOW_BACKEND_RUN_BACKGROUND_SCHEDULER_IN_CREATE_APP=false\nexport M8FLOW_BACKEND_UPGRADE_DB=false\nexport M8FLOW_BACKEND_SW_UPGRADE_DB=false\nexec python -m celery -A m8flow_backend.background_processing.celery_worker:celery_app \\\n  beat --loglevel \"${M8FLOW_BACKEND_CELERY_LOG_LEVEL:-info}\" \\\n  --schedule /var/run/m8flow-beat/schedule\n"]` | Container command. It sets up the backend's environment and starts Celery Beat |
| commonAnnotations | object | `{}` | Annotations added to every object the chart creates |
| commonLabels | object | `{}` | Labels added to every object the chart creates |
| config.M8FLOW_SCHEDULER_POLL_SECONDS | string | `"10"` | Seconds between timer polls published to the queue |
| containerSecurityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| containerSecurityContext.capabilities.drop | list | `["ALL"]` | Linux capabilities to drop |
| containerSecurityContext.enabled | bool | `false` | Apply the container security context |
| containerSecurityContext.privileged | bool | `false` | Run the container privileged |
| containerSecurityContext.readOnlyRootFilesystem | bool | `false` | Mount the root filesystem read-only |
| containerSecurityContext.runAsGroup | int | `1001` | Group ID the container runs as |
| containerSecurityContext.runAsNonRoot | bool | `false` | Require the container to run as a non-root user |
| containerSecurityContext.runAsUser | int | `1001` | User ID the container runs as |
| containerSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| diagnosticMode.args | list | `["infinity"]` | Arguments used in diagnostic mode |
| diagnosticMode.command | list | `["sleep"]` | Command used in diagnostic mode |
| diagnosticMode.enabled | bool | `false` | Diagnostic mode: replaces the command so the container idles for debugging. Probes are disabled |
| existingSecret | string | `""` | Required. The same Secret as m8flow-backend's `existingSecret` |
| extraEnvVars | list | `[{"name":"M8FLOW_BACKEND_USE_UV","value":"false"}]` | Extra environment variables for the container |
| extraEnvVarsCM | string | `""` | Name of a ConfigMap with extra environment variables |
| extraEnvVarsSecret | string | `""` | Name of a Secret with extra environment variables |
| extraVolumeMounts | list | `[]` | Extra volume mounts for the container |
| extraVolumes | list | `[]` | Extra volumes for the pods |
| fullnameOverride | string | `""` | Override the full object name |
| hostAliases | list | `[]` | Extra /etc/hosts entries for the pods |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.pullSecrets | list | `[]` | Names of Secrets used to pull the image from a private registry |
| image.registry | string | `"docker.io"` | Image registry |
| image.repository | string | `"m8flow/m8flow-backend"` | Image repository |
| image.tag | string | `""` | Required. The same released tag as m8flow-backend |
| lifecycleHooks | object | `{}` | Lifecycle hooks for the container |
| nameOverride | string | `""` | Override the chart name in object names |
| nodeSelector | object | `{}` | Node labels the pods must be scheduled on |
| podAnnotations | object | `{}` | Annotations for the pods |
| podLabels | object | `{}` | Extra labels for the pods |
| podSecurityContext.enabled | bool | `false` | Apply the pod security context |
| podSecurityContext.fsGroup | int | `1001` | Group ID that owns mounted volumes |
| priorityClassName | string | `""` | Priority class for the pods |
| replicaCount | int | `1` | Number of pods. Only 1 is allowed; the chart refuses any other value |
| resources.limits.cpu | string | `"100m"` | CPU limit |
| resources.limits.memory | string | `"256Mi"` | Memory limit |
| resources.requests.cpu | string | `"25m"` | CPU request |
| resources.requests.memory | string | `"128Mi"` | Memory request |
| resourcesPreset | string | `"nano"` | Bitnami resource preset, used only when `resources` is empty. Set `resources` explicitly for production |
| schedulerName | string | `""` | Scheduler for the pods. Empty uses the default scheduler |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount (for example an IAM role for IRSA) |
| serviceAccount.automountServiceAccountToken | bool | `false` | Mount the ServiceAccount token in the pods |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pods |
| serviceAccount.name | string | `""` | ServiceAccount name. Generated from the release name when empty and `create` is true |
| sharedConfigMap | string | `"m8flow-backend"` | ConfigMap loaded first: the m8flow-backend release's own ConfigMap, so Beat uses the backend's settings |
| terminationGracePeriodSeconds | string | `""` | Seconds the pod is given to shut down |
| tolerations | list | `[]` | Tolerations for the pods |
| topologySpreadConstraints | list | `[]` | Topology spread constraints for the pods |
| updateStrategy.type | string | `"Recreate"` | Keep `Recreate`: a rolling update would run two Beats at once and double every poll |

## Changes

Each release's changes are listed in the `artifacthub.io/changes` annotation of [`Chart.yaml`](Chart.yaml) and on the repository's GitHub Releases page.

## License

Apache License 2.0. See [LICENSE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/LICENSE) and [NOTICE](https://github.com/AOT-Technologies/m8flow-charts/blob/main/NOTICE).

----------------------------------------------
Generated by [helm-docs](https://github.com/norwoodj/helm-docs) from `README.md.gotmpl`. Edit that file, then run `make docs`.
