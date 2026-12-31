# Terraform modules

Modules Terraform de WildRydes Secure AgentCore V2.

## Regles de module

Chaque module doit contenir au minimum :

```text
versions.tf
variables.tf
locals.tf
main.tf
outputs.tf
README.md
```

Ajouter `iam.tf`, `logging.tf`, `alarms.tf` ou `policies.tf` lorsque le module le justifie.

## Modules

| Module | Rôle |
|---|---|
| `fastapi_lambda` | Service FastAPI sur Lambda et registre d'annulation |
| `api_gateway_v2_ingress` | API Gateway en réponse diffusée |
| `frontend_static_site` | Front, S3 et CloudFront |
| `cognito_web_auth` | Comptes utilisateurs |
| `trip_tools_lambda` | Outils de voyage appelés par l'agent |
| `flight_search_lambda` | Recherche de vols appelée par l'agent |
| `dynamodb_trips` | Données de voyage |
| `ecr_container_repository` | Dépôts d'images |

L'agent (Runtime, Memory, Gateway) est décrit dans `infra/environments/test/agentcore_native.tf`.

## Definition of Done

Un module est pret lorsqu il respecte les points suivants :

- variables documentees ;
- outputs documentes ;
- tags communs appliques ;
- IAM least privilege ;
- aucun secret expose ;
- Terraform fmt et validate OK ;
- criteres d acceptation couverts ;
- dependances explicites ;
- tests ou procedure de validation disponibles.
