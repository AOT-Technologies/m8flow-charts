#!/usr/bin/env bash
# Render every chart with each of its ci/*-values.yaml files and validate the
# output against the Kubernetes OpenAPI schemas with kubeconform.
#
#   scripts/validate-templates.sh [chart-dir ...]
#
# With no arguments, every application chart under charts/ is checked.
# Environment:
#   KUBERNETES_VERSION  schema version to validate against (default 1.36.0)
set -euo pipefail

KUBERNETES_VERSION="${KUBERNETES_VERSION:-1.36.0}"
cd "$(dirname "$0")/.."

if [[ $# -gt 0 ]]; then
  charts=("$@")
else
  mapfile -t charts < <(find charts -mindepth 1 -maxdepth 1 -type d | sort)
fi

failed=0
for chart in "${charts[@]}"; do
  chart="${chart%/}"
  if [[ "$(yq '.type // "application"' "$chart/Chart.yaml")" == "library" ]]; then
    echo "== $chart: library chart, nothing to render"
    continue
  fi
  helm dependency build "$chart" >/dev/null

  shopt -s nullglob
  values_files=("$chart"/ci/*-values.yaml)
  shopt -u nullglob
  if [[ ${#values_files[@]} -eq 0 ]]; then
    echo "::error file=$chart::no ci/*-values.yaml; add one with the chart's required values"
    failed=1
    continue
  fi

  for values in "${values_files[@]}"; do
    echo "== $chart with $values"
    if ! helm template ci-release "$chart" --namespace ci --values "$values" \
        | kubeconform -strict -summary -output text \
            -kubernetes-version "$KUBERNETES_VERSION" \
            -schema-location default; then
      echo "::error file=$values::$chart does not render to valid Kubernetes $KUBERNETES_VERSION manifests"
      failed=1
    fi
  done
done

exit "$failed"
