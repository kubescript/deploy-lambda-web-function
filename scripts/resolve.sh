#!/usr/bin/env bash
set -euo pipefail

fail() { echo "::error::$1"; exit 1; }

[ -f "$PACKAGE" ] || fail "package '$PACKAGE' not found"
case "$PACKAGE" in *.zip) ;; *) fail "package must be a .zip file" ;; esac
[[ "$FUNCTION_NAME" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || fail "function-name must have 1-64 letters, digits, '-' or '_'"
[ -n "$ARTIFACTS_BUCKET" ] || fail "artifacts-bucket is required"
[ -n "$VERSION" ] || fail "version must not be empty"
case "$VERSION" in */*) fail "version must not contain '/'" ;; esac

if [ -n "$TIMEOUT_SECONDS" ]; then
  [[ "$TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] && [ "$TIMEOUT_SECONDS" -ge 3 ] && [ "$TIMEOUT_SECONDS" -le 900 ] \
    || fail "timeout-seconds must be between 3 and 900"
fi
if [ -n "$MAX_CONCURRENCY" ]; then
  [[ "$MAX_CONCURRENCY" =~ ^[0-9]+$ ]] && [ "$MAX_CONCURRENCY" -ge 1 ] && [ "$MAX_CONCURRENCY" -le 128 ] \
    || fail "max-concurrency-per-environment must be between 1 and 128"
fi
case "$APPLICATION_LOG_LEVEL" in ""|TRACE|DEBUG|INFO|WARN|ERROR) ;; *) fail "invalid application-log-level '$APPLICATION_LOG_LEVEL'" ;; esac
case "$WAIT" in true|false) ;; *) fail "wait must be true or false" ;; esac
case "$INSTALL_AWS_CLI" in auto|always|never) ;; *) fail "install-aws-cli must be auto, always or never" ;; esac
if [ -n "$ENDPOINT_NAME" ]; then
  [ "$WAIT" = "true" ] || fail "endpoint-name requires wait: true"
  [[ "$ENDPOINT_WEIGHT" =~ ^[0-9]+$ ]] && [ "$ENDPOINT_WEIGHT" -ge 1 ] && [ "$ENDPOINT_WEIGHT" -le 100 ] \
    || fail "endpoint-weight must be between 1 and 100"
fi

region="${REGION:-${AWS_REGION:-${AWS_DEFAULT_REGION:-}}}"
[ -n "$region" ] || fail "Set region or AWS_REGION"

prefix="${ARTIFACTS_PREFIX#/}"
prefix="${prefix%/}"
key="${prefix:+$prefix/}$VERSION/$(basename "$PACKAGE")"

unzipped=$(unzip -l "$PACKAGE" | tail -1 | awk '{print $1}')
echo "Package: $(du -h "$PACKAGE" | cut -f1) zipped, $((unzipped / 1024 / 1024)) MB unzipped"
if [ "$unzipped" -gt $((512 * 1024 * 1024)) ]; then
  fail "package is larger than 512 MB unzipped"
fi

{
  echo "region=$region"
  echo "key=$key"
} >> "$GITHUB_OUTPUT"
