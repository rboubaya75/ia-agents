output "function_name" {
  description = "Nom de la fonction."
  value       = aws_lambda_function.this.function_name
}

# L'integration STREAM d'API Gateway vise cet ARN et non `invoke_arn` : ce dernier passe
# par l'API Invoke, qui attend la fin de la reponse avant de la rendre.
output "response_streaming_invoke_arn" {
  description = "ARN d'invocation en reponse diffusee, cible de l'integration API Gateway."
  value       = aws_lambda_function.this.response_streaming_invoke_arn
}

output "timeout_seconds" {
  description = "Duree maximale d'une invocation."
  value       = local.timeout_seconds
}

output "role_arn" {
  description = "Role d'execution, a autoriser dans la politique du Runtime AgentCore."
  value       = aws_iam_role.this.arn
}

output "log_group_name" {
  description = "Groupe de journaux de la fonction."
  value       = aws_cloudwatch_log_group.this.name
}

output "operations_table_name" {
  description = "Registre d'annulation partage."
  value       = aws_dynamodb_table.operations.name
}
