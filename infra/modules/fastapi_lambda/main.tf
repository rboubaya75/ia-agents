# V2-ADR-021 — service FastAPI sur Lambda, en reponse diffusee.
#
# L'image est celle que sert uvicorn partout ailleurs. AWS Lambda Web Adapter, embarque
# comme extension, relaie chaque invocation vers son port HTTP. Lambda n'est rattache a
# aucun VPC : la fonction n'appelle que des services AWS publics, sous signature IAM.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  function_name = "${var.name_prefix}-fastapi"

  # La fonction doit survivre a l'agent, sans quoi elle serait coupee avant d'emettre
  # l'evenement terminal du flux.
  timeout_seconds = var.agent_deadline_seconds + 30
}

# ---------------------------------------------------------------------------
# Registre d'annulation partage — V2-ADR-011, V2-ADR-021
# ---------------------------------------------------------------------------

resource "aws_dynamodb_table" "operations" {
  name         = "${var.name_prefix}-operations"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "operationId"

  attribute {
    name = "operationId"
    type = "S"
  }

  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  # Pas de restauration a un instant donne : une entree ne sert que pendant la reponse
  # qu'elle designe, il n'y a rien a restaurer.

  server_side_encryption {
    enabled = true
  }

  tags = var.common_tags
}

# ---------------------------------------------------------------------------
# Droits
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${local.function_name}-role"
  description        = "Role d'execution du service FastAPI V2 sur Lambda (V2-ADR-021)."
  assume_role_policy = data.aws_iam_policy_document.assume_role.json

  tags = var.common_tags
}

data "aws_iam_policy_document" "service" {
  statement {
    sid       = "WriteFunctionLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  statement {
    sid       = "ShareCancellationRegistry"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.operations.arn]
  }
}

resource "aws_iam_role_policy" "service" {
  name   = "service"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.service.json
}

# Un Runtime est invoque a travers son endpoint : les deux ARN sont evalues.
data "aws_iam_policy_document" "runtime_invoke" {
  count = var.runtime_enabled ? 1 : 0

  statement {
    sid       = "InvokeOnlyConfiguredAgentRuntime"
    actions   = ["bedrock-agentcore:InvokeAgentRuntime"]
    resources = [var.agentcore_runtime_arn, "${var.agentcore_runtime_arn}/*"]
  }

  statement {
    sid       = "DenyUnverifiedRuntimeUserDelegation"
    effect    = "Deny"
    actions   = ["bedrock-agentcore:InvokeAgentRuntimeForUser"]
    resources = [var.agentcore_runtime_arn, "${var.agentcore_runtime_arn}/*"]
  }
}

resource "aws_iam_role_policy" "runtime_invoke" {
  count = var.runtime_enabled ? 1 : 0

  name   = "runtime-invoke"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.runtime_invoke[0].json
}

# Lambda lit l'image avec sa propre identite de service, pas avec le role de la fonction.
# Sans cette politique, il tente de l'ajouter lui-meme au depot, hors de Terraform.
data "aws_iam_policy_document" "image_pull" {
  statement {
    sid     = "LambdaImageRetrieval"
    actions = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "aws:sourceArn"
      values   = ["arn:${data.aws_partition.current.partition}:lambda:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:function:*"]
    }
  }
}

resource "aws_ecr_repository_policy" "image_pull" {
  repository = var.ecr_repository_name
  policy     = data.aws_iam_policy_document.image_pull.json
}

# ---------------------------------------------------------------------------
# Fonction
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.logs_kms_key_arn == "" ? null : var.logs_kms_key_arn

  tags = var.common_tags
}

resource "aws_lambda_function" "this" {
  function_name = local.function_name
  description   = "Service FastAPI V2, reponses diffusees (V2-ADR-021)."
  role          = aws_iam_role.this.arn
  package_type  = "Image"
  image_uri     = var.image_uri
  architectures = ["x86_64"]
  memory_size   = var.memory_size
  timeout       = local.timeout_seconds

  environment {
    variables = {
      SSE_KEEPALIVE_SECONDS             = tostring(var.sse_keepalive_seconds)
      COGNITO_ISSUER                    = var.cognito_issuer
      COGNITO_APP_CLIENT_ID             = var.cognito_app_client_id
      JWKS_CACHE_TTL_SECONDS            = tostring(var.jwks_cache_ttl_seconds)
      JWKS_STALE_TOLERANCE_SECONDS      = tostring(var.jwks_stale_tolerance_seconds)
      JWKS_REFRESH_MIN_INTERVAL_SECONDS = tostring(var.jwks_refresh_min_interval_seconds)
      AGENTCORE_RUNTIME_ARN             = var.runtime_enabled ? var.agentcore_runtime_arn : ""
      AGENT_RUNTIME_ENDPOINT_NAME       = var.agent_runtime_endpoint_name
      AGENT_DEADLINE_SECONDS            = tostring(var.agent_deadline_seconds)
      OPERATIONS_TABLE_NAME             = aws_dynamodb_table.operations.name
    }
  }

  tags = var.common_tags

  depends_on = [
    aws_cloudwatch_log_group.this,
    aws_ecr_repository_policy.image_pull,
    aws_iam_role_policy.service,
    aws_iam_role_policy.runtime_invoke,
  ]
}
