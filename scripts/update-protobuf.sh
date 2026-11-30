#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
error() { printf 'protobuf: %s\n' "$*" >&2; exit 1; }
validate_version() { [[ "$1" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*))?$ ]] || error "invalid compiler release: $1"; }
validate_sha() { [[ "$1" =~ ^[[:xdigit:]]{40}$ ]] || error "invalid API SHA: $1"; }
validate_digest() { [[ "$1" =~ ^[[:xdigit:]]{64}$ ]] || error "invalid asset SHA-256: $1"; }
source rpc/loggregator_v2/.protobuf-versions
validate_version "$PROTOC_VERSION"
validate_digest "$PROTOC_SHA256"
validate_sha "$LOGGREGATOR_API_REF"
: "${COMPONENT:?}" "${GITHUB_OUTPUT:?}"
case "$COMPONENT" in
    protoc)
        old="$PROTOC_VERSION"
        release="$(curl --fail --location --silent --show-error --retry 3 https://api.github.com/repos/protocolbuffers/protobuf/releases/latest)"
        new="$(jq -er '.tag_name | select(type == "string") | ltrimstr("v")' <<< "$release")"
        validate_version "$new"
        # Normalize an omitted patch component; 36.2 and 36.2.0 are equal.
        old_numeric="$old"; new_numeric="$new"
        [[ "$old" == *.*.* ]] || old_numeric="$old.0"
        [[ "$new" == *.*.* ]] || new_numeric="$new.0"
        if [[ "$new_numeric" == "$old_numeric" || "$(printf '%s\n' "$old_numeric" "$new_numeric" | sort -V | head -n1)" == "$new_numeric" ]]; then
            echo 'changed=false' >> "$GITHUB_OUTPUT"
            exit 0
        fi
        asset="protoc-${new}-linux-x86_64.zip"
        digest="$(jq -er --arg asset "$asset" '[.assets[] | select(.name == $asset)] | select(length == 1) | .[0].digest | select(type == "string" and startswith("sha256:")) | ltrimstr("sha256:")' <<< "$release")"
        validate_digest "$digest"
        PROTOC_VERSION="$new"
        PROTOC_SHA256="$digest"
        compare="https://github.com/protocolbuffers/protobuf/compare/v${old}...v${new}"
        ;;
    loggregator-api)
        old="$LOGGREGATOR_API_REF"
        # ls-remote returns SHA<TAB>ref for the upstream default branch HEAD.
        remote="$(git ls-remote https://github.com/cloudfoundry/loggregator-api.git HEAD)"
        new="$(cut -f1 <<< "$remote")"
        validate_sha "$new"
        if [[ "$new" == "$old" ]]; then echo 'changed=false' >> "$GITHUB_OUTPUT"; exit 0; fi
        LOGGREGATOR_API_REF="$new"
        compare="https://github.com/cloudfoundry/loggregator-api/compare/${old}...${new}"
        ;;
    *) error "unknown update component: $COMPONENT" ;;
esac
versions=rpc/loggregator_v2/.protobuf-versions
tmp="$(mktemp "${versions}.XXXXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf 'PROTOC_VERSION=%s\nPROTOC_SHA256=%s\nLOGGREGATOR_API_REF=%s\n' "$PROTOC_VERSION" "$PROTOC_SHA256" "$LOGGREGATOR_API_REF" > "$tmp"
chmod --reference="$versions" "$tmp"
mv "$tmp" "$versions"
{
    echo 'changed=true'
    echo "old_value=$old"
    echo "new_value=$new"
    echo "compare=$compare"
    echo "protoc_asset=protoc-${PROTOC_VERSION}-linux-x86_64.zip"
    echo "protoc_version=$PROTOC_VERSION"
    echo "protoc_sha256=$PROTOC_SHA256"
} >> "$GITHUB_OUTPUT"
