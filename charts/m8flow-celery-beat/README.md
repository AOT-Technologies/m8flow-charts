# m8flow Celery Beat

Publishes the periodic timer poll. Beat sends
`m8flow_backend.scheduler.poll_due_task` to the Celery queue every
`M8FLOW_SCHEDULER_POLL_SECONDS` (10 by default); `m8flow-celery-worker` runs it
and starts whatever BPMN timers are due.

Without Beat the task is registered on the worker but nothing ever publishes
it, so timer events never fire. Celery Beat is the only scheduler in next-gen:
`M8FLOW_BACKEND_RUN_BACKGROUND_SCHEDULER_IN_CREATE_APP` is only an env-var name
mapping, with no in-process scheduler behind it.

Beat runs the `m8flow-backend` image with a different command. It publishes
only: it executes no task, serves no traffic and never migrates the database.
There is deliberately no Service, no Ingress and no HPA.

## Exactly one instance

Every Beat publishes the same poll, so two of them double every timer poll.

- `replicaCount` must stay `1`; `templates/deployment.yaml` refuses any other
  value.
- The update strategy is `Recreate`, because a rolling update would run the old
  and new Beat together for the overlap.
- Never add an HPA.

## Prerequisites

- `m8flow-backend` installed in the namespace (its ConfigMap is loaded first)
- `m8flow-celery-worker` running, or nothing executes the published poll
- `m8flow-redis` running: the Celery broker
- The Secret `m8flow-app-secrets` (from
  `m8flow-deployment/scripts/m8flow-app-secrets.py`)

## Install

```bash
helm dependency build charts/m8flow-celery-beat
helm upgrade --install m8flow-celery-beat charts/m8flow-celery-beat -n dev \
  -f ../m8flow-deployment/k8s/helm-values/dev/m8flow-celery-beat.yaml
```

`image.tag` must be the tag `m8flow-backend` runs. Beat imports the backend's
Celery app, so it shares the backend's code and its Alembic migration chain.
Deploy it with the backend, never on its own: in m8flow's
`m8flow-backend/devx-config.yaml` it is one of the backend's
`additional_workloads`, so CD patches both together.

## Configuration

Environment comes from three places, and for a key in more than one the last
wins:

1. `sharedConfigMap` (default `m8flow-backend`): broker URL, database, tenancy.
2. This chart's `config`: `M8FLOW_SCHEDULER_POLL_SECONDS`.
3. `existingSecret`: the same Secret the backend family uses.

The container command sets up the same environment as
`m8flow-backend/bin/run_m8flow_celery_worker.sh` before starting Beat, because
that script has `worker` and `flower` modes but no `beat` mode.

| Parameter | Description | Default |
|---|---|---|
| `replicaCount` | Pods; only `1` is allowed | `1` |
| `image.tag` | Required; the same released tag as `m8flow-backend` | `""` |
| `sharedConfigMap` | ConfigMap loaded first | `m8flow-backend` |
| `existingSecret` | Required; the backend family's Secret | `""` |
| `config.M8FLOW_SCHEDULER_POLL_SECONDS` | Seconds between polls | `"10"` |
| `updateStrategy.type` | Keep `Recreate` | `Recreate` |
| `resources` | Requests and limits | 25m/128Mi, 100m/256Mi |

## Check it works

```bash
kubectl logs -n <env> deploy/m8flow-celery-beat | grep -i "Scheduler: Sending due task"
kubectl logs -n <env> deploy/m8flow-celery-worker | grep -c poll_due_task
```

Beat logs a line per poll, and the worker logs each execution. In the app, a
process with a timer should advance once the timer is due.
