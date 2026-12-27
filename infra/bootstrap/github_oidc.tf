resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  # GitHub emet deux formats de sujet. Le depot date du 14 juin 2026 et garde l'ancien,
  # mais un renommage ou un transfert le fait passer au format immuable, avec les
  # identifiants numeriques. Les deux designent ce depot et lui seul.
  subject_prefixes = [
    "repo:${var.github_owner}/${var.github_repo}",
    "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}",
  ]

  plan_subjects = flatten([
    for prefix in local.subject_prefixes : [
      for branch in var.plan_branches : "${prefix}:ref:refs/heads/${branch}"
    ]
  ])

  apply_subjects = [
    for prefix in local.subject_prefixes : "${prefix}:environment:${var.apply_environment}"
  ]
}

# StringEquals et non StringLike : aucun joker, donc ni pull request ni autre branche.
data "aws_iam_policy_document" "github_trust" {
  for_each = {
    plan  = local.plan_subjects
    apply = local.apply_subjects
  }

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = each.value
    }
  }
}
