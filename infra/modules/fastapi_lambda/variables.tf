variable "name_prefix" {
  type        = string
  description = "Prefixe des noms de ressources."
}

variable "common_tags" {
  type        = map(string)
  description = "Tags appliques a chaque ressource."
  default     = {}
}

variable "image_uri" {
  type        = string
  description = "Image fastapi, designee par digest (V2-LLD-001 §4.1)."

  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.image_uri))
    error_message = "image_uri doit designer l'image par digest (depot@sha256:...) : un tag pourrait designer deux images differentes."
  }
}

variable "ecr_repository_name" {
  type        = string
  description = "Depot ECR de l'image. Le module y autorise le service Lambda a la lire."
}

variable "memory_size" {
  type        = number
  description = "Memoire de la fonction, en Mo. La part de processeur lui est proportionnelle."
  default     = 1024
}

variable "agent_deadline_seconds" {
  type        = number
  description = "Duree maximale d'une reponse de l'agent. La duree maximale de la fonction en decoule."
  default     = 120

  validation {
    condition     = var.agent_deadline_seconds >= 10 && var.agent_deadline_seconds <= 840
    error_message = "agent_deadline_seconds doit tenir entre 10 s et 840 s : Lambda s'arrete a 900 s et le module garde 30 s de marge."
  }
}

variable "sse_keepalive_seconds" {
  type        = number
  description = "Periode du signal d'activite SSE (V2-LLD-001 §7.3)."
}

variable "cognito_issuer" {
  type        = string
  description = "Valeur attendue du claim iss (V2-LLD-001 §7.1.3)."
}

variable "cognito_app_client_id" {
  type        = string
  description = "Identifiant de l'application cliente attendu dans le jeton (V2-LLD-001 §7.1.3)."
}

variable "jwks_cache_ttl_seconds" {
  type        = number
  description = "Duree de vie du cache JWKS (V2-LLD-001 §7.1.4)."
}

variable "jwks_stale_tolerance_seconds" {
  type        = number
  description = "Tolerance d'usage d'un JWKS perime (V2-ADR-020)."
}

variable "jwks_refresh_min_interval_seconds" {
  type        = number
  description = "Intervalle minimal entre deux rafraichissements JWKS."
}

# Un booleen et non un test sur l'ARN : lors du premier deploiement, l'ARN du Runtime
# n'est connu qu'apres l'apply, et Terraform refuse un `count` qui en dependrait.
variable "runtime_enabled" {
  type        = bool
  description = "Vrai lorsque agentcore_runtime_arn designe un Runtime. Faux : reponses factices, sans appel au modele."
}

variable "agentcore_runtime_arn" {
  type        = string
  description = "ARN du Runtime AgentCore invoque par fastapi."
  default     = ""
}

variable "agent_runtime_endpoint_name" {
  type        = string
  description = "Nom de l'endpoint du Runtime."
}

variable "log_retention_days" {
  type        = number
  description = "Retention des journaux de la fonction."
  default     = 30
}

variable "logs_kms_key_arn" {
  type        = string
  description = "CMK chiffrant les journaux. Vide = chiffrement gere par CloudWatch Logs."
  default     = ""
}
