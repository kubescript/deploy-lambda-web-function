#!/usr/bin/env bash
set -euo pipefail

version_id=$(aws s3api put-object \
  --bucket "$ARTIFACTS_BUCKET" \
  --key "$KEY" \
  --body "$PACKAGE" \
  --query VersionId --output text)

if [ -z "$version_id" ] || [ "$version_id" = "None" ] || [ "$version_id" = "null" ]; then
  echo "::error::s3://$ARTIFACTS_BUCKET has no versioning: Lambda Web Functions requires a versioned bucket"
  exit 1
fi

echo "key=$KEY" >> "$GITHUB_OUTPUT"
echo "version-id=$version_id" >> "$GITHUB_OUTPUT"
echo "Package uploaded to s3://$ARTIFACTS_BUCKET/$KEY ($version_id)" >> "$GITHUB_STEP_SUMMARY"
