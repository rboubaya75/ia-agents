variable "aws_account_id" {
  type        = string
  description = "Compte AWS cible. Sans defaut : le socle refuse de s'appliquer ailleurs."

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id doit contenir 12 chiffres."
  }
}

variable "region" {
  type        = string
  description = "Region du bucket d'etat, identique a celle du backend."
  default     = "eu-west-3"
}

variable "state_bucket_name" {
  type        = string
  description = "Bucket d'etat Terraform. Doit etre identique a la valeur de infra/environments/test/backend.tf."
  default     = "ia-agents-tfstate-8d40a4df"
}

variable "name_prefix" {
  type        = string
  description = "Prefixe des ressources applicatives. Borne les roles IAM que la CI peut creer."
  default     = "wildrydes-test"
}

variable "github_owner" {
  type        = string
  description = "Proprietaire du depot GitHub."
  default     = "rboubaya75"
}

variable "github_owner_id" {
  type        = string
  description = "Identifiant numerique du proprietaire, present dans le format immuable du jeton GitHub."
  default     = "71382131"
}

variable "github_repo" {
  type        = string
  description = "Nom du depot GitHub."
  default     = "ia-agents"
}

variable "github_repo_id" {
  type        = string
  description = "Identifiant numerique du depot, present dans le format immuable du jeton GitHub."
  default     = "1269041068"
}

variable "plan_branches" {
  type        = list(string)
  description = "Branches dont les workflows peuvent prendre le role de plan."
  default     = ["migration/secure-agentcore-v1", "migration/secure-agentcore-v2"]
}

variable "apply_environment" {
  type        = string
  description = "Environnement GitHub seul autorise a prendre le role d'apply."
  default     = "test"
}
