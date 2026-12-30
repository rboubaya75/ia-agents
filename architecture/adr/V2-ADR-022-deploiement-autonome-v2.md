# V2-ADR-022 — La V2 se déploie sans la V1

- **Statut :** Accepted
- **Branche cible :** `migration/secure-agentcore-v2`
- **Gate :** V2-G1
- **Amende :** `V2-ADR-021` (points 5 et 6 de la décision)
- **Dépendances :** `V2-ADR-001`, `V2-ADR-002`, `V2-ADR-021`

## Contexte

La branche V2 contenait déjà le code de l'agent, sa mémoire, ses outils et leur Terraform. Mais seul
un workflow réservé à la branche V1 savait construire l'image de l'agent et créer le Runtime. Pour
obtenir un chatbot V2, il fallait donc déployer d'abord toute la V1, dont une façade Lambda et une
API Gateway que la V2 n'utilise pas.

Les deux branches partagent en outre le même état Terraform et les mêmes noms de ressources. Un
déploiement V1 lancé après un déploiement V2 aurait proposé de supprimer les ressources V2.

Le compte AWS est vide : c'est le moment le moins coûteux pour séparer les deux.

## Décision

1. **`v2-platform-deploy.yml` déploie toute la V2** : agent, service FastAPI et front.
2. **Une seule bascule Terraform**, `enable_platform`, crée l'agent et le service ensemble.
3. **La façade Lambda V1 et son API Gateway quittent la branche V2**, avec leurs modules, scripts,
   tests et workflows.
4. **Seul le service FastAPI peut invoquer le Runtime.** Tout autre rôle est refusé par la politique
   du Runtime, quels que soient ses droits IAM.
5. **L'image de l'agent porte un tag dérivé du contenu de `deploy-agentcore`.** Tant que ce dossier
   ne change pas, l'agent n'est ni reconstruit ni redéployé.
6. **`v2-destroy.yml` détruit l'environnement** à la demande. Il partage un verrou avec le déploiement :
   les deux ne tournent jamais ensemble. `test-terraform-stack.yml` ne fait que contrôler les PR, sans
   accès à AWS.

La branche V1 devient une archive. Elle ne doit plus être déployée dans ce compte.

## Options écartées

| Option | Motif |
|---|---|
| Garder la V1 comme prérequis | Deux branches à maintenir, deux déploiements à enchaîner, et un risque de suppression croisée |
| Donner à la V2 son propre état Terraform et laisser la V1 déployée à côté | Doublerait les ressources pour une V1 que personne n'utilise |
| Réécrire l'agent pour la V2 | Sans lien avec l'autonomie du déploiement. Le code actuel fonctionne et la V2 en possède sa copie |

## Conséquences

- Un seul workflow, sur une seule branche, mène d'un compte vide à un chatbot.
- Les limites de la façade V1 disparaissent avec elle : plus de plafond de 29 s sur une réponse.
- L'agent et le service sont testés ensemble : un test vérifie que l'agent accepte la requête que le
  service émet réellement.
- Il n'existe plus de réponse factice en environnement déployé. Le mode factice reste réservé au
  développement local et à la CI.
- Revenir à la V1 demande de détruire l'environnement V2 au préalable.

## Ce qui reste à prouver au premier déploiement

- la création de l'agent et du service en un seul `apply` : la V1 le faisait en deux temps ;
- le démarrage de l'image de l'agent avec les dépendances mises à jour ;
- une réponse complète, du navigateur au modèle.

## Références

- `V2-ADR-021` ; `docs/runbooks/deployer-la-v2.md` ;
- `.github/workflows/v2-platform-deploy.yml`, `.github/workflows/v2-destroy.yml` ;
- `infra/environments/test/agentcore_native.tf`, `infra/environments/test/v2_api.tf`.
