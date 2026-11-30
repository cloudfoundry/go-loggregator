#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" &> /dev/null && pwd)"
source "$SCRIPT_DIR/.protobuf-versions"
cd "$SCRIPT_DIR/../.."
error() { printf 'protobuf: %s\n' "$*" >&2; exit 1; }
[[ "$PROTOC_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*))?$ ]] || error 'invalid compiler release'
[[ "$LOGGREGATOR_API_REF" =~ ^[[:xdigit:]]{40}$ ]] || error 'invalid API SHA'
# Release 36.2 reports `libprotoc 36.2`; Go headers use a different v7.36.2 convention.
actual="$(protoc --version 2>/dev/null || true)"
if [[ "$actual" != "libprotoc $PROTOC_VERSION" ]]; then
    error "expected libprotoc $PROTOC_VERSION, found ${actual:-missing protoc}; see https://protobuf.dev/installation/"
fi
TMP_DIR="$(mktemp -d)"

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

git init --quiet "$TMP_DIR/loggregator-api"
git -C "$TMP_DIR/loggregator-api" remote add origin https://github.com/cloudfoundry/loggregator-api.git
git -C "$TMP_DIR/loggregator-api" fetch --depth 1 origin "$LOGGREGATOR_API_REF"
git -C "$TMP_DIR/loggregator-api" checkout --quiet FETCH_HEAD

printf 'protoc: '
protoc --version
printf 'protoc-gen-go: '
go tool protoc-gen-go --version
printf 'protoc-gen-go-grpc: '
go tool protoc-gen-go-grpc --version
printf 'loggregator-api: %s\n' "$LOGGREGATOR_API_REF"

mkdir "$TMP_DIR/staging"
protoc -I="$TMP_DIR" \
    --plugin=protoc-gen-go="$(go tool -n protoc-gen-go)" \
    --plugin=protoc-gen-go-grpc="$(go tool -n protoc-gen-go-grpc)" \
    --go_out="$TMP_DIR/staging" \
    --go_opt=module=code.cloudfoundry.org/go-loggregator/v10 \
    --go-grpc_out="$TMP_DIR/staging" \
    --go-grpc_opt=module=code.cloudfoundry.org/go-loggregator/v10 \
    "$TMP_DIR"/loggregator-api/v2/*.proto
staging="$TMP_DIR/staging/rpc/loggregator_v2"
for proto in "$TMP_DIR"/loggregator-api/v2/*.proto; do
    output="$(basename "$proto" .proto).pb.go"
    [[ -s "$staging/$output" ]] || error "missing generated output: $output"
    # Protos declaring a service must also produce gRPC bindings.
    if grep -Eq '^[[:space:]]*service[[:space:]]+[[:alnum:]_]+[[:space:]]*\{' "$proto"; then
        grpc_output="$(basename "$proto" .proto)_grpc.pb.go"
        [[ -s "$staging/$grpc_output" ]] || error "missing generated output: $grpc_output"
    fi
done
shopt -s nullglob
outputs=("$staging"/*.pb.go)
[[ ${#outputs[@]} -gt 0 ]] || error 'no generated outputs'
# Do not touch committed outputs until the entire compiler invocation succeeds.
rm -f "$SCRIPT_DIR"/*.pb.go
mv "${outputs[@]}" "$SCRIPT_DIR/"
