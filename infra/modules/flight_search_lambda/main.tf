# Outil `search_flights` de la Gateway AgentCore — V2-ADR-023.

resource "archive_file" "this" {
  type             = "zip"
  output_path      = "${path.module}/flight_search.zip"
  output_file_mode = "0666"

  # Le contenu, et non `source_dir` : Terraform voit ainsi chaque modification du code.
  dynamic "source" {
    for_each = fileset(var.source_dir, "*.{py,csv,txt}")

    content {
      content  = file("${var.source_dir}/${source.value}")
      filename = source.value
    }
  }
}

# Terraform cree le secret vide : la cle est deposee a la main dans la console, et ne
# passe ainsi ni par le depot, ni par l'etat Terraform, ni par les plans archives en CI.
resource "aws_secretsmanager_secret" "provider_key" {
  name        = var.secret_name
  description = "Cle API du fournisseur de recherche de vols (texte brut)."

  # Sans cela, le nom resterait reserve 30 jours apres une destruction et le deploiement
  # suivant echouerait.
  recovery_window_in_days = 0

  tags = var.tags
}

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
  name               = "${var.function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${var.function_name}"
  retention_in_days = var.log_retention_days

  tags = var.tags
}

data "aws_iam_policy_document" "execution" {
  statement {
    sid       = "WriteFunctionLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  statement {
    sid       = "ReadProviderKey"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.provider_key.arn]
  }
}

resource "aws_iam_role_policy" "execution" {
  name   = "${var.function_name}-execution"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.execution.json
}

resource "aws_lambda_function" "this" {
  function_name    = var.function_name
  role             = aws_iam_role.this.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  architectures    = ["arm64"]
  filename         = archive_file.this.output_path
  source_code_hash = archive_file.this.output_base64sha256
  memory_size      = 256

  # Plus long que l'appel au fournisseur (15 s), plus court que l'attente de l'agent (20 s).
  timeout = 18

  environment {
    variables = {
      PROVIDER_SECRET_ARN = aws_secretsmanager_secret.provider_key.arn
      LOG_LEVEL           = "INFO"
    }
  }

  tags = var.tags

  depends_on = [
    aws_cloudwatch_log_group.this,
    aws_iam_role_policy.execution,
  ]
}
