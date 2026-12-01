#!/usr/bin/env bash
set -euo pipefail

has_lambda_web() { command -v aws >/dev/null 2>&1 && aws lambda-web help >/dev/null 2>&1; }

if [ "$INSTALL_AWS_CLI" = "never" ] || { [ "$INSTALL_AWS_CLI" = "auto" ] && has_lambda_web; }; then
  has_lambda_web || { echo "::error::The AWS CLI on the runner has no lambda-web commands (set install-aws-cli: auto)"; exit 1; }
  aws --version
  exit 0
fi

case "$(uname -m)" in
  x86_64) arch=x86_64 ;;
  aarch64|arm64) arch=aarch64 ;;
  *) echo "::error::Unsupported runner architecture $(uname -m)"; exit 1 ;;
esac

dir="$RUNNER_TEMP/aws-cli-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
rm -rf "$dir" && mkdir -p "$dir"
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${arch}.zip" -o "$dir/awscliv2.zip"
unzip -q "$dir/awscliv2.zip" -d "$dir"
sudo "$dir/aws/install" --update >/dev/null
rm -rf "$dir"
aws --version
has_lambda_web || { echo "::error::The installed AWS CLI has no lambda-web commands"; exit 1; }
