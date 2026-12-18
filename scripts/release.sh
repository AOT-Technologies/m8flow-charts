#!/usr/bin/env bash
# Publish every chart whose Chart.yaml version is not in the registry yet.
#
#   scripts/release.sh             package, push, sign and create GitHub Releases
#   DRY_RUN=1 scripts/release.sh   only report what would be published
#
# The registry is the source of truth: a chart version that is already there
# is never pushed again (GHCR does not make tags immutable, so this script
# does). Re-running after a partial failure is safe: published charts are
# skipped, and any that are missing their signature get signed.
#
# Environment (all set by GitHub Actions):
#   GITHUB_REPOSITORY_OWNER, GITHUB_REPOSITORY, GITHUB_SHA, GH_TOKEN
#   REGISTRY   default ghcr.io/<owner>/charts
#   SIGN       1 (default) to sign with cosign keyless, 0 to skip
#   DRY_RUN    1 to change nothing
set -euo pipefail
cd "$(dirname "$0")/.."

owner="${GITHUB_REPOSITORY_OWNER:-aot-technologies}"
REGISTRY="${REGISTRY:-ghcr.io/${owner,,}/m8flow-charts}"
SIGN="${SIGN:-1}"
DRY_RUN="${DRY_RUN:-0}"
REPOSITORY="${GITHUB_REPOSITORY:-AOT-Technologies/m8flow-charts}"
SIGNER_IDENTITY="^https://github.com/${REPOSITORY}/\.github/workflows/release\.yaml@refs/heads/main$"
OIDC_ISSUER="https://token.actions.githubusercontent.com"
PKG_DIR=.release-packages
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"

log() { echo "== $*"; }
run() { if [[ "$DRY_RUN" == "1" ]]; then echo "   (dry run) $*"; else "$@"; fi; }

# Prints the digest and returns 0 when the version exists, returns 1 when it
# does not, and 2 when that cannot be established, so an auth problem or a
# registry outage can never look like "not published" and lead to an
# overwrite.
#
# GHCR answers "denied" (403) both for a package that does not exist yet and
# for one this token cannot read, so "denied" alone proves nothing. Every
# version this script publishes also gets a GitHub Release <chart>-<version>:
# when that Release exists, the version is published and we refuse to push.
published_digest() {
  local ref=$1 name=$2 version=$3 out rel
  if out=$(helm show chart "$ref" --version "$version" 2>&1); then
    sed -n 's/^Digest: //p' <<<"$out"
    return 0
  fi
  # The package exists and this version is not in it.
  if grep -qE ': not found$|response status code 404|MANIFEST_UNKNOWN|NAME_UNKNOWN' <<<"$out"; then
    return 1
  fi
  if grep -qE 'response status code 403|denied' <<<"$out"; then
    if rel=$(gh api "repos/${REPOSITORY}/releases/tags/${name}-${version}" 2>&1 >/dev/null); then
      echo "::error::$name $version has a GitHub Release but the registry denied reading it; refusing to push over it: $out" >&2
      return 2
    fi
    if grep -q 'HTTP 404' <<<"$rel"; then
      return 1   # never released: a new package or a new version
    fi
    echo "::error::cannot check the GitHub Release for $name $version: $rel" >&2
    return 2
  fi
  echo "::error::cannot tell whether $ref:$version is published: $out" >&2
  return 2
}

is_signed() {
  cosign verify "$1" \
    --certificate-identity-regexp "$SIGNER_IDENTITY" \
    --certificate-oidc-issuer "$OIDC_ISSUER" >/dev/null 2>&1
}

release_notes() {
  local chart=$1 name=$2 version=$3
  echo "## Changes"
  echo
  yq '.annotations["artifacthub.io/changes"] // "[]"' "$chart/Chart.yaml" \
    | yq '.[] | "- **" + .kind + "**: " + .description'
  echo
  echo "## Install"
  echo
  echo '```console'
  echo "helm install $name oci://$REGISTRY/$name --version $version"
  echo '```'
  echo
  echo "App version: \`$(yq '.appVersion' "$chart/Chart.yaml")\`"
}

{
  echo "## Chart release"
  echo
  echo "| Chart | Version | Result |"
  echo "|-------|---------|--------|"
} >>"$SUMMARY"

new=0
for chart in $(find charts -mindepth 1 -maxdepth 1 -type d | sort); do
  name=$(yq '.name' "$chart/Chart.yaml")
  version=$(yq '.version' "$chart/Chart.yaml")
  ref="oci://$REGISTRY/$name"

  rc=0
  digest=$(published_digest "$ref" "$name" "$version") || rc=$?
  if [[ "$rc" == "2" ]]; then
    exit 1
  fi
  if [[ "$rc" == "0" ]]; then
    if [[ "$SIGN" == "1" && -n "$digest" ]] && ! is_signed "$REGISTRY/$name@$digest"; then
      log "$name $version is published but unsigned: signing $digest"
      run cosign sign --yes "$REGISTRY/$name@$digest"
      echo "| $name | $version | signed existing artifact |" >>"$SUMMARY"
    else
      log "$name $version already published"
    fi
    continue
  fi

  log "$name $version: publishing"
  new=$((new + 1))
  if [[ "$(yq '.dependencies // [] | length' "$chart/Chart.yaml")" != "0" ]]; then
    helm dependency build "$chart"
  fi
  helm package "$chart" --destination "$PKG_DIR"
  pkg="$PKG_DIR/$name-$version.tgz"

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "   (dry run) helm push $pkg oci://$REGISTRY"
    echo "| $name | $version | would publish |" >>"$SUMMARY"
    continue
  fi

  push_out=$(helm push "$pkg" "oci://$REGISTRY" 2>&1)
  echo "$push_out"
  digest=$(sed -n 's/^Digest: //p' <<<"$push_out")
  if [[ -z "$digest" ]]; then
    echo "::error::helm push did not report a digest for $name $version" >&2
    exit 1
  fi

  if [[ "$SIGN" == "1" ]]; then
    cosign sign --yes "$REGISTRY/$name@$digest"
  fi

  tag="$name-$version"
  if gh release view "$tag" >/dev/null 2>&1; then
    log "GitHub Release $tag exists; leaving it"
  else
    gh release create "$tag" "$pkg" \
      --title "$name $version" \
      --notes "$(release_notes "$chart" "$name" "$version")" \
      --target "${GITHUB_SHA:-$(git rev-parse HEAD)}" \
      --latest=false
  fi
  echo "| $name | $version | published \`$digest\` |" >>"$SUMMARY"
done

if [[ "$new" == "0" ]]; then
  log "nothing new to publish"
  echo "| - | - | nothing new to publish |" >>"$SUMMARY"
fi
