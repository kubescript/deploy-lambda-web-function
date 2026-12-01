# Deploy to AWS Lambda Web Functions

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

A GitHub Action that deploys a web application package to [AWS Lambda Web Functions](https://docs.aws.amazon.com/lambda/latest/dg/web-functions.html). It uploads the `.zip` to a versioned S3 bucket, creates a new revision with the full service configuration, and waits for it to become Active. Optionally, it then routes an endpoint to the new revision.

## Features

- **Versioned packages:** `<artifacts-prefix>/<version>/<file>.zip` in a versioned bucket. Each revision is pinned to the S3 object version.
- **Full revision config by input:**
  - runtime, execution role and VPC network connector;
  - timeout and concurrency per environment;
  - environment variables, KMS key and logging.
- **Validation before upload:** size (512 MB unzipped), ranges, reserved environment variables.
- **Waits for Active:** fails the step with the reason when the revision ends `Failed`.
- **Endpoint routing:** endpoints with auto-deployment `Disabled` can be set to 100% or to a canary split.
- **AWS OIDC:** assume a role without static credentials.
- **AWS CLI:** installs the latest AWS CLI v2 when the runner's CLI has no `lambda-web` commands.

## How Web Functions revisions work

- **Settings:** revisions are immutable and do not inherit settings from the previous one. Every deploy must pass the whole configuration (environment variables, timeout, connector…), which is why everything here is an input.
- **Packages:** a revision references a specific S3 object version. Deleting that version leaves the revision `Failed` for good, so keep the versions your rollback targets need.
- **Endpoints:** an endpoint with `LatestRevision` sends 100% of its traffic to each new Active revision on its own. An endpoint with `Disabled` keeps its weights until you change them (`endpoint-name`).

## Prerequisites

### Bucket

Versioning enabled, and a bucket policy that lets Lambda read the revisions' objects:

```json
{
  "Effect": "Allow",
  "Principal": { "Service": "lambda.amazonaws.com" },
  "Action": ["s3:GetObject", "s3:GetObjectVersion"],
  "Resource": "arn:aws:s3:::<bucket>/*",
  "Condition": {
    "StringEquals": { "aws:SourceAccount": "<account>" },
    "ArnLike": { "aws:SourceArn": "arn:aws:lambda:<region>:<account>:web-function/<function>/revision/*" }
  }
}
```

### Permissions of the deploy role

```json
[
  { "Effect": "Allow", "Action": ["s3:PutObject"], "Resource": "arn:aws:s3:::<bucket>/*" },
  {
    "Effect": "Allow",
    "Action": [
      "lambda:CreateWebFunctionRevision",
      "lambda:GetWebFunctionRevision",
      "lambda:GetWebFunctionEndpoint",
      "lambda:UpdateWebFunctionEndpoint"
    ],
    "Resource": [
      "arn:aws:lambda:<region>:<account>:web-function/<function>",
      "arn:aws:lambda:<region>:<account>:web-function/<function>/*"
    ]
  },
  {
    "Effect": "Allow",
    "Action": "lambda:PassNetworkConnector",
    "Resource": [
      "arn:aws:lambda:<region>:<account>:network-connector:<connector-id>",
      "arn:aws:lambda:<region>:<account>:network-connector:<connector-id>:*"
    ]
  },
  {
    "Effect": "Allow",
    "Action": "iam:PassRole",
    "Resource": "<execution-role-arn>",
    "Condition": { "StringEquals": { "iam:PassedToService": "lambda.amazonaws.com" } }
  }
]
```

`lambda:PassNetworkConnector` is only needed with `network-connector-arn`; `GetWebFunctionEndpoint` and `UpdateWebFunctionEndpoint` only with `endpoint-name`.

With `role-to-assume`, the job needs `permissions: id-token: write`.

## Usage

```yaml
jobs:
  deploy:
    runs-on: ubuntu-24.04-arm
    permissions:
      contents: read
      id-token: write
    steps:
      - uses: actions/checkout@v4

      # ... build function.zip for linux/arm64 ...

      - name: Deploy (Lambda Web Functions)
        uses: kubescript/deploy-lambda-web-function@v1
        with:
          role-to-assume: arn:aws:iam::123456789012:role/github-actions-my-app
          region: sa-east-1
          function-name: my-app
          package: out/function.zip
          artifacts-bucket: my-app-lambda-artifacts
          execution-role-arn: arn:aws:iam::123456789012:role/my-app-web-function
          network-connector-arn: arn:aws:lambda:sa-east-1:123456789012:network-connector:nc-0123:1
          timeout-seconds: '900'
          max-concurrency-per-environment: '32'
          environment-variables: |
            NODE_ENV=production
            NODE_OPTIONS=--max-old-space-size=1536
            APP_SECRET_ID=prod/my-app
```

### Canary on an endpoint with auto-deployment `Disabled`

```yaml
      - uses: kubescript/deploy-lambda-web-function@v1
        with:
          # ... same inputs ...
          endpoint-name: main
          endpoint-weight: '10'
```

The new revision gets 10% and the revision that had the top weight keeps 90%. Run again with `endpoint-weight: '100'`, or update the endpoint in your IaC, to finish the rollout.

## Inputs

| Input | Required | Default | Description |
|-------|----------|---------|-------------|
| `function-name` | ✅ | | Web Function name |
| `package` | ✅ | | Local path to the `.zip` (≤ 512 MB unzipped) |
| `artifacts-bucket` | ✅ | | Versioned S3 bucket for the packages |
| `artifacts-prefix` | | `''` | Key prefix inside the bucket |
| `version` | | `${{ github.sha }}` | Version segment of the key; default revision description |
| `runtime` | | `nodejs24.x` | Runtime identifier |
| `execution-role-arn` | ✅ | | Role the function assumes |
| `network-connector-arn` | | `''` | Version-qualified egress network connector ARN (VPC, HomeRegion endpoints only) |
| `timeout-seconds` | | `''` | 3–900; bounds the whole streamed response. Empty = service default (30) |
| `max-concurrency-per-environment` | | `''` | 1–128. Empty = service default (64) |
| `environment-variables` | | `''` | One `KEY=VALUE` per line (`#` comments allowed). No secrets: load them at runtime |
| `description` | | `''` | Revision description. Empty = `version` |
| `kms-key-arn` | | `''` | KMS key for code and environment variables |
| `application-log-level` | | `''` | `TRACE`, `DEBUG`, `INFO`, `WARN` or `ERROR` |
| `log-group` | | `''` | CloudWatch Logs log group |
| `wait` | | `true` | Wait until the revision is Active |
| `endpoint-name` | | `''` | Endpoint (auto-deployment `Disabled`) to route to the new revision |
| `endpoint-weight` | | `100` | Percentage for the new revision on `endpoint-name` |
| `role-to-assume` | | `''` | IAM role to assume via OIDC |
| `region` | | `''` | AWS Region. Empty = `AWS_REGION` of the job |
| `install-aws-cli` | | `auto` | `auto`, `always` or `never` |

## Outputs

| Output | Description |
|--------|-------------|
| `revision-id` | ID of the new revision |
| `s3-key` | S3 key of the package |
| `s3-version-id` | S3 object version the revision is pinned to |

## Notes

- Web Functions run on **arm64** only. Build native dependencies for Linux arm64; an arm64 runner or the Lambda base image for arm64 is the simplest way.
- `AWS_REGION`, `AWS_LAMBDA_*` and the other variables reserved by Lambda are rejected in `environment-variables`.

## License

Apache 2.0. See [LICENSE](LICENSE).
