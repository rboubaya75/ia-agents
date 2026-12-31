variable "function_name" {
  type        = string
  description = "Nom de la fonction."
}

variable "source_dir" {
  type        = string
  description = "Dossier du code Python de l'outil."
}

variable "secret_name" {
  type        = string
  description = "Nom du secret Secrets Manager portant la cle du fournisseur de vols."
}

variable "log_retention_days" {
  type        = number
  description = "Retention des journaux de la fonction."
  default     = 30
}

variable "tags" {
  type        = map(string)
  description = "Tags appliques a chaque ressource."
  default     = {}
}
