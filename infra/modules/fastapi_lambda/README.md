# `fastapi_lambda`

Service FastAPI de la V2 sur AWS Lambda, en réponse diffusée (`V2-ADR-021`).

Le module crée la fonction à partir d'une image ECR, son rôle, ses journaux et la table
DynamoDB qui partage les demandes d'annulation. API Gateway appartient à
`api_gateway_v2_ingress`.

## À savoir

- **L'image embarque AWS Lambda Web Adapter** (voir le `Dockerfile`). Sans lui, la fonction
  démarre mais ne répond jamais. Le workflow de qualité vérifie sa présence.
- **L'image se désigne par digest.** Un tag est refusé.
- **La durée de la fonction vaut `agent_deadline_seconds` + 30 s**, pour laisser passer
  l'événement final du flux.
- **`runtime_enabled = false` donne des réponses factices**, sans appel au modèle.
- **`role_arn` doit figurer dans la politique du Runtime**, qui refuse tout rôle absent de sa
  liste, même doté des droits IAM.
- **La table ne contient aucun message** : propriétaire, état et expiration de l'opération.

## Vérifier un déploiement

```bash
python scripts/verify_lambda_service.py --function-name wildrydes-test-fastapi --path /ready
```

Un code 200 prouve que l'image démarre dans Lambda et que les clés publiques de Cognito sont
chargées. Le workflow `v2-platform-deploy` l'exécute après chaque déploiement.
