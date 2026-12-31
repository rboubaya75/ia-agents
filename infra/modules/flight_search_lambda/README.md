# `flight_search_lambda`

Outil `search_flights` : recherche de vols en lecture seule, exposé à l'agent par la Gateway
AgentCore (`V2-ADR-023`). Le code est dans `lambda/flight_search`.

- **La clé du fournisseur n'est pas gérée par Terraform.** Le module crée le secret vide ; la clé se
  dépose dans la console Secrets Manager. Sans elle, l'outil répond qu'il n'est pas configuré.
- **Aucune identité ne sort d'AWS** : seulement le trajet, les dates, le nombre de voyageurs et la
  classe.
- **Changer de fournisseur** : écrire un module à côté de `serpapi.py`, avec la même fonction
  `search`, et l'importer dans `handler.py`.
