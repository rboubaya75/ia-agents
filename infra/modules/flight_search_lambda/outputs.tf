output "function_name" {
  description = "Nom de la fonction."
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "ARN de la fonction, cible de la Gateway."
  value       = aws_lambda_function.this.arn
}

output "provider_secret_name" {
  description = "Secret ou deposer la cle du fournisseur de vols."
  value       = aws_secretsmanager_secret.provider_key.name
}
