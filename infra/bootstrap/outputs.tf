output "state_bucket_name" {
  description = "Doit etre identique a la valeur de infra/environments/test/backend.tf."
  value       = aws_s3_bucket.state.bucket
}

output "repository_secret_aws_role_arn" {
  description = "Valeur du secret AWS_ROLE_ARN au niveau du DEPOT GitHub."
  value       = aws_iam_role.ci_plan.arn
}

output "environment_secret_aws_role_arn" {
  description = "Valeur du secret AWS_ROLE_ARN au niveau de l'ENVIRONNEMENT GitHub protege."
  value       = aws_iam_role.ci_apply.arn
}
