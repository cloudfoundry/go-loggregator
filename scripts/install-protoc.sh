#!/bin/bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/rpc/loggregator_v2/.protobuf-versions"
[[ "$PROTOC_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*))?$ ]] || { echo 'Invalid compiler release' >&2; exit 1; }
[[ "$PROTOC_SHA256" =~ ^[[:xdigit:]]{64}$ ]] || { echo 'Invalid compiler SHA-256' >&2; exit 1; }
: "${GITHUB_PATH:?set GITHUB_PATH to receive the installed compiler path}"
install="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/protoc.XXXXXXXX")"
trap 'rm -rf "$install"' EXIT
asset="protoc-${PROTOC_VERSION}-linux-x86_64.zip"
curl --fail --location --silent --show-error --retry 3 \
    --output "$install/protoc.zip" \
    "https://github.com/protocolbuffers/protobuf/releases/download/v${PROTOC_VERSION}/$asset"
printf '%s  %s\n' "$PROTOC_SHA256" "$install/protoc.zip" | sha256sum --check
unzip -q "$install/protoc.zip" -d "$install"
rm "$install/protoc.zip"
"$install/bin/protoc" --version
printf '%s\n' "$install/bin" >> "$GITHUB_PATH"
trap - EXIT
