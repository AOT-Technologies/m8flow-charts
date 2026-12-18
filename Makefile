# Local equivalents of the CI checks. Needs: helm 4, ct, yamllint, yamale,
# helm-docs, kubeconform and yq on PATH (see CONTRIBUTING.md).
#
#   make check            everything CI runs on a pull request
#   make docs             regenerate chart READMEs and the deploy guide's version list
#   make lint             ct lint against develop (changed charts, version bump)
#   make template         render every chart and validate with kubeconform
#   make package          package every chart into .release-packages/

TARGET_BRANCH ?= develop
REMOTE        ?= origin
KUBERNETES_VERSION ?= 1.36.0
HELM_DOCS_TEMPLATES = --template-files=$(CURDIR)/_templates.gotmpl --template-files=README.md.gotmpl

.PHONY: help check deps docs docs-check lint lint-all template package clean

help:
	@sed -n 's/^#   //p' $(MAKEFILE_LIST)

check: docs-check lint template

deps:
	@for c in charts/*/; do helm dependency build "$$c" >/dev/null || exit 1; done

docs:
	helm-docs --chart-search-root charts $(HELM_DOCS_TEMPLATES)
	python3 scripts/update-deploy-guide.py

docs-check: docs
	@test -z "$$(git status --porcelain -- charts)" || { git status --short -- charts; echo "READMEs changed: commit them"; exit 1; }

lint:
	ct lint --config ct.yaml --lint-conf lintconf.yaml --remote $(REMOTE) --target-branch $(TARGET_BRANCH)

lint-all:
	ct lint --config ct.yaml --lint-conf lintconf.yaml --all --check-version-increment=false

template:
	KUBERNETES_VERSION=$(KUBERNETES_VERSION) scripts/validate-templates.sh

package: deps
	@mkdir -p .release-packages
	@for c in charts/*/; do helm package "$$c" --destination .release-packages || exit 1; done

clean:
	rm -rf .release-packages charts/*/charts charts/*/tmpcharts
