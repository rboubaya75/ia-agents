# Jobs sans environnement GitHub : plans, verifications et construction des images.

resource "aws_iam_role" "ci_plan" {
  name               = "ia-agents-ci-plan"
  description        = "GitHub Actions : plans Terraform et publication d'images."
  assume_role_policy = data.aws_iam_policy_document.github_trust["plan"].json
}

resource "aws_iam_role_policy_attachment" "ci_plan_read_only" {
  role       = aws_iam_role.ci_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "ci_plan" {
  statement {
    sid       = "EcrLogin"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PushProjectImages"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = ["arn:aws:ecr:${var.region}:${var.aws_account_id}:repository/${var.name_prefix}-*"]
  }

  # Enumere plutot que Get* : ce joker couvrirait aussi les jetons d'identite et le
  # contenu des memoires utilisateur.
  statement {
    sid    = "ReadAgentCoreControlPlane"
    effect = "Allow"
    actions = [
      "bedrock-agentcore:GetAgentRuntime",
      "bedrock-agentcore:GetAgentRuntimeEndpoint",
      "bedrock-agentcore:GetGateway",
      "bedrock-agentcore:GetGatewayTarget",
      "bedrock-agentcore:GetMemory",
      "bedrock-agentcore:ListAgentRuntimeEndpoints",
      "bedrock-agentcore:ListAgentRuntimeVersions",
      "bedrock-agentcore:ListAgentRuntimes",
      "bedrock-agentcore:ListGatewayTargets",
      "bedrock-agentcore:ListGateways",
      "bedrock-agentcore:ListMemories",
      "bedrock-agentcore:ListTagsForResource",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ci_plan" {
  name   = "ia-agents-ci-plan"
  role   = aws_iam_role.ci_plan.id
  policy = data.aws_iam_policy_document.ci_plan.json
}
