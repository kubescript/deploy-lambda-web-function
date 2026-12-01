#!/usr/bin/env bash
set -euo pipefail

env_json='{}'
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  [ -z "${line// }" ] && continue
  case "$line" in \#*) continue ;; esac
  case "$line" in *=*) ;; *) echo "::error::environment-variables line without '=': ${line%%=*}"; exit 1 ;; esac
  name="${line%%=*}"
  value="${line#*=}"
  [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || { echo "::error::Invalid environment variable name '$name'"; exit 1; }
  case "$name" in AWS_REGION|AWS_LAMBDA_*|_HANDLER|LAMBDA_TASK_ROOT|LAMBDA_RUNTIME_DIR)
    echo "::error::$name is reserved by Lambda"; exit 1 ;;
  esac
  env_json=$(jq -c --arg k "$name" --arg v "$value" '. + {($k): $v}' <<< "$env_json")
done <<< "$ENVIRONMENT_VARIABLES"

build_config=$(jq -nc \
  --arg runtime "$RUNTIME" \
  --arg bucket "$ARTIFACTS_BUCKET" \
  --arg key "$KEY" \
  --arg version "$VERSION_ID" \
  '{runtimeConfig: {runtime: $runtime}, codeConfig: {s3Object: {bucket: $bucket, key: $key, versionId: $version}}}')

service_config=$(jq -nc \
  --arg role "$EXECUTION_ROLE_ARN" \
  --arg connector "$NETWORK_CONNECTOR_ARN" \
  --arg timeout "$TIMEOUT_SECONDS" \
  --arg concurrency "$MAX_CONCURRENCY" \
  --arg logLevel "$APPLICATION_LOG_LEVEL" \
  --arg logGroup "$LOG_GROUP" \
  --argjson env "$env_json" \
  '{executionRoleArn: $role}
   + (if $connector != "" then {egressNetworkConnectorArn: $connector} else {} end)
   + (if $timeout != "" then {timeoutSeconds: ($timeout | tonumber)} else {} end)
   + (if $concurrency != "" then {maxConcurrencyPerEnvironment: ($concurrency | tonumber)} else {} end)
   + (if ($env | length) > 0 then {environmentVariables: $env} else {} end)
   + (if $logLevel != "" or $logGroup != "" then
        {telemetryConfig: {loggingConfig: (
          (if $logLevel != "" then {applicationLogLevel: $logLevel} else {} end)
          + (if $logGroup != "" then {logGroup: $logGroup} else {} end))}}
      else {} end)')

args=(
  --function-name "$FUNCTION_NAME"
  --description "${DESCRIPTION:0:256}"
  --build-config "$build_config"
  --service-config "$service_config"
)
[ -n "$KMS_KEY_ARN" ] && args+=(--kms-key-arn "$KMS_KEY_ARN")

revision_id=$(aws lambda-web create-web-function-revision "${args[@]}" --query revisionId --output text)
echo "revision-id=$revision_id" >> "$GITHUB_OUTPUT"
echo "Created revision $revision_id of $FUNCTION_NAME ($(jq 'length' <<< "$env_json") environment variables)"

if [ "$WAIT" = "true" ]; then
  if ! aws lambda-web wait web-function-revision-active --function-name "$FUNCTION_NAME" --revision-id "$revision_id"; then
    aws lambda-web get-web-function-revision --function-name "$FUNCTION_NAME" --revision-id "$revision_id" \
      --query '{state: state, reason: stateReason}' --output json || true
    echo "::error::Revision $revision_id did not become Active"
    exit 1
  fi
  echo "Revision \`$revision_id\` Active" >> "$GITHUB_STEP_SUMMARY"
else
  echo "Revision \`$revision_id\` created (not waited)" >> "$GITHUB_STEP_SUMMARY"
fi
