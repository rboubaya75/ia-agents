variable "name_prefix" {
  type        = string
  description = "Prefix applied to every resource name."
}

variable "common_tags" {
  type        = map(string)
  description = "Tags applied to every resource."
  default     = {}
}

# ---------------------------------------------------------------------------
# Cible — V2-ADR-021
# ---------------------------------------------------------------------------

variable "lambda_function_name" {
  type        = string
  description = "Fonction invoquee par les routes. Le module lui accorde la permission d'invocation."
}

variable "lambda_streaming_invoke_arn" {
  type        = string
  description = "ARN d'invocation en reponse diffusee (`response_streaming_invoke_arn`), et non `invoke_arn`."
}

# ---------------------------------------------------------------------------
# Identité — V2-LLD-001 §7.1
# ---------------------------------------------------------------------------

variable "cognito_user_pool_arn" {
  type        = string
  description = "ARN du pool Cognito adossant l'authorizer de la passerelle (V2-LLD-001 §7.1)."
}

# Declarer au moins un scope est ce qui fait basculer l'authorizer COGNITO_USER_POOLS
# sur le chemin « jeton d'acces ». Liste vide = chemin « jeton d'identite », et tout
# jeton d'acces est alors refuse au bord.
#
# `aws.cognito.signin.user.admin` est le seul scope qu'un flux SRP obtienne : les scopes
# d'un resource server passent par le flux OAuth2 code d'autorisation, que le front
# n'emploie pas. Il atteste donc « jeton d'acces valide de ce pool », pas un droit
# metier — ce qui est exactement la finalite de §7.1.1 pour ce controle, l'identite de
# confiance restant etablie par FastAPI.
variable "authorization_scopes" {
  type        = list(string)
  description = "Scopes OAuth exiges sur les methodes. Non vide = la passerelle attend un jeton d'acces ; vide = elle attend un jeton d'identite."
  default     = ["aws.cognito.signin.user.admin"]

  validation {
    condition     = length(var.authorization_scopes) > 0
    error_message = "Une liste vide ferait attendre un jeton d'identite a la passerelle, alors que le front presente un jeton d'acces. Le changer suppose de changer aussi le jeton emis par le front."
  }
}

# ---------------------------------------------------------------------------
# Streaming — V2-LLD-001 §7.0, §7.3
# ---------------------------------------------------------------------------

variable "conversation_timeout_milliseconds" {
  type        = number
  description = "Duree maximale d'une reponse conversationnelle vue de la passerelle. Doit depasser celle de la fonction, demarrage a froid compris."

  validation {
    condition     = var.conversation_timeout_milliseconds >= 50 && var.conversation_timeout_milliseconds <= 900000
    error_message = "En mode STREAM, API Gateway accepte de 50 ms a 900 000 ms (15 minutes)."
  }
}

# ---------------------------------------------------------------------------
# Chemin unique — V2-ADR-016, V2-LLD-001 §7.4, precondition 9 de §16.5
# ---------------------------------------------------------------------------

variable "origin_verify_header_name" {
  type        = string
  description = "En-tete injecte par CloudFront et exige par la politique de ressource de la passerelle (V2-LLD-001 §7.4)."
  default     = "x-origin-verify"
}

variable "origin_verify_secret" {
  type        = string
  description = "Valeur partagee entre CloudFront et la politique de ressource. Rend CloudFront seul chemin joignable."
  sensitive   = true

  validation {
    condition     = length(var.origin_verify_secret) >= 32
    error_message = "Le secret de chemin unique doit faire au moins 32 caracteres : il est le seul obstacle a l'appel direct de la passerelle."
  }
}

# ---------------------------------------------------------------------------
# Exploitation
# ---------------------------------------------------------------------------

variable "stage_name" {
  type        = string
  description = "Nom du stage de la passerelle."
  default     = "v1"
}

variable "log_retention_days" {
  type        = number
  description = "Retention des journaux d'acces du stage."
  default     = 30
}

variable "logs_kms_key_arn" {
  type        = string
  description = "CMK chiffrant les journaux d'acces (V2-LLD-001 §12.1). La cle doit autoriser logs.<region>.amazonaws.com sur le contexte /aws/apigateway/* : sans quoi la creation du groupe echoue."
  default     = ""
}

# Le role de journalisation d'API Gateway est un singleton compte + region, pas une
# propriete du stage. Le module le provisionne parce que sans lui son propre stage
# echoue ; la variable existe pour le cas ou le compte le porte deja — seconde instance
# du module dans la region, ou role gere par une autre equipe.
variable "manage_account_cloudwatch_role" {
  type        = bool
  description = "Cree le role de journalisation d'API Gateway et le designe au compte. Faux suppose qu'un role valide est deja regle pour la region, sans quoi le stage echoue a l'apply."
  default     = true
}

variable "throttling_rate_limit" {
  type        = number
  description = "Debit soutenu autorise sur le stage."
  default     = 20
}

variable "throttling_burst_limit" {
  type        = number
  description = "Rafale autorisee sur le stage."
  default     = 40
}

variable "web_acl_arn" {
  type        = string
  description = "ARN du web ACL WAF associe au stage (V2-ADR-016, precondition 8 de §16.5). Vide = aucune association."
  default     = ""
}
