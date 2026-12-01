#!/usr/bin/env bash
set -euo pipefail

endpoint=$(aws lambda-web get-web-function-endpoint --function-name "$FUNCTION_NAME" --endpoint-name "$ENDPOINT_NAME" --output json)
mode=$(jq -r '.autoDeploymentMode // empty' <<< "$endpoint")
if [ "$mode" = "LatestRevision" ]; then
  echo "::notice::Endpoint $ENDPOINT_NAME follows the latest revision; nothing to route"
  exit 0
fi

if [ "$ENDPOINT_WEIGHT" -eq 100 ]; then
  weights=$(jq -nc --arg r "$REVISION_ID" '[{revisionId: $r, weight: 100}]')
else
  current=$(jq -r --arg r "$REVISION_ID" \
    '[.revisionWeights[]? | select(.revisionId != $r)] | sort_by(-.weight) | .[0].revisionId // empty' <<< "$endpoint")
  [ -n "$current" ] || { echo "::error::Endpoint $ENDPOINT_NAME has no other revision to keep $((100 - ENDPOINT_WEIGHT))% on"; exit 1; }
  weights=$(jq -nc --arg new "$REVISION_ID" --arg old "$current" --argjson w "$ENDPOINT_WEIGHT" \
    '[{revisionId: $new, weight: $w}, {revisionId: $old, weight: (100 - $w)}]')
fi

aws lambda-web update-web-function-endpoint \
  --function-name "$FUNCTION_NAME" \
  --endpoint-name "$ENDPOINT_NAME" \
  --revision-weights "$weights" >/dev/null
aws lambda-web wait web-function-endpoint-updated --function-name "$FUNCTION_NAME" --endpoint-name "$ENDPOINT_NAME"
echo "Endpoint \`$ENDPOINT_NAME\`: $weights" >> "$GITHUB_STEP_SUMMARY"
