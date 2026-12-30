# V2-ADR-021 — FastAPI sur Lambda en réponse diffusée

- **Statut :** Accepted
- **Branche cible :** `migration/secure-agentcore-v2`
- **Gate :** V2-G1
- **Remplace :** `V2-ADR-007` (ECS/Fargate, VPC, ALB, NAT)
- **Amende :** `V2-ADR-001` (segment API Gateway → FastAPI), `V2-ADR-009` (unité de déploiement),
  `V2-ADR-011` (intégration privée, registre d'annulation)
- **Dépendances :** `V2-ADR-016`, `V2-ADR-020`

## Contexte

`V2-ADR-007` a retenu ECS/Fargate pour porter FastAPI. Le motif principal était le streaming : une
réponse d'agent dure de quelques secondes à deux minutes et doit s'afficher au fil de l'eau, ce que
Lambda derrière API Gateway ne savait pas faire. Un serveur permanent imposait un VPC, un ALB, un
NAT et des endpoints privés, soit environ 210 USD par mois avant le premier message.

Deux faits ont changé :

- API Gateway REST sait transmettre une réponse Lambda au fil de l'eau
  (`responseTransferMode = STREAM`), jusqu'à 15 minutes ;
- le projet repart dans un compte AWS vide. Aucune ressource ECS n'y existe : changer de plateforme
  n'oblige à migrer ni données ni utilisateurs.

L'objectif immédiat est un chatbot utilisable, avec peu de trafic.

## Décision

FastAPI s'exécute sur **AWS Lambda**, hors VPC, derrière le REST API Regional déjà en place :

```text
Navigateur -> CloudFront -> API Gateway REST (Cognito, STREAM)
           -> Lambda (image FastAPI + Lambda Web Adapter)
           -> AgentCore Runtime
```

1. **L'image ne change pas de nature.** Elle démarre `uvicorn` sur le port 8000. AWS Lambda Web
   Adapter, embarqué dans `/opt/extensions`, relaie chaque invocation vers ce port. Hors de Lambda,
   rien ne l'exécute : la même image sert en local et en CI.
2. **Les deux routes sont en mode `STREAM`**, annulation comprise. Le mode se règle sur
   l'adaptateur, donc pour la fonction entière.
3. **Les durées se déduisent l'une de l'autre** : réponse de l'agent 120 s, fonction 150 s,
   passerelle 160 s. Une seule variable les règle, `fastapi_agent_deadline_seconds`.
4. **L'annulation passe par DynamoDB** (section suivante).
5. **L'ARN du Runtime est repris du même stack Terraform**, sans saisie. Tant que le Runtime
   n'existe pas, le service répond de façon factice et le déploiement l'annonce.
6. **La politique du Runtime autorise deux rôles**, la façade V1 et le service V2, et refuse tous
   les autres. Sans cet ajout, le Runtime rejetait le service V2 quels que soient ses droits IAM.

L'identité ne change pas : l'authorizer Cognito filtre au bord, puis FastAPI revérifie la signature
du jeton (`V2-ADR-020`).

## Registre d'annulation

Lambda réserve un environnement d'exécution à chaque requête en cours. La demande d'annulation
arrive donc toujours dans un **autre** environnement que celui qui diffuse la réponse, et le registre
en mémoire de la première version ne pouvait plus fonctionner.

| Élément | Choix |
|---|---|
| Table | `<préfixe>-operations`, clé `operationId`, facturation à l'usage |
| Contenu | propriétaire (`actorId`), état, expiration. Ni message ni réponse |
| États | `active` → `cancel_requested` → `closed` |
| Annulation | écriture conditionnée au propriétaire, à l'état et à l'expiration. Tout refus donne 404, sans dire si l'opération existe |
| Lecture | toutes les secondes pendant la réponse, en **cohérence forte** (`V2-ADR-011`) |
| Fin | l'état `closed` est conservé jusqu'à expiration : une demande tardive ne ressuscite rien |
| DynamoDB indisponible | la conversation est refusée (503) à l'ouverture ; pendant la réponse, une lecture en échec est retentée et ne coupe rien |

**Limite.** L'annulation arrête la diffusion vers l'utilisateur, pas le travail déjà lancé dans le
Runtime : celui-ci se termine et reste facturé. C'était déjà le cas auparavant. L'arrêt de la session
côté Runtime (`StopRuntimeSession`) reste à étudier.

## Preuves

### Essai sur AWS

Compte cible, `eu-west-3`, décembre 2026, avec le code FastAPI réel et un agent simulé :

| Mesure | Résultat |
|---|---|
| Premier octet, démarrage à froid | 2,45 s |
| Premier octet, fonction déjà active | 0,30 s |
| Retard de chaque fragment | 0,03 s au plus |
| Réponse de 120 s | terminée normalement, 24 fragments en 120,3 s |
| Agent silencieux pendant 40 s | flux maintenu par 2 signaux d'activité |
| 5 conversations simultanées | 5 réussies |

### Simulation locale

Vrai code, vrai adaptateur, deux environnements séparés, DynamoDB et Runtime simulés : jeton
vérifié, appel du Runtime, annulation d'un environnement à l'autre en environ 1 s, refus d'un tiers,
réutilisation de l'environnement après une annulation.

### Ce qui reste à prouver au premier déploiement

- l'essai AWS a utilisé une archive zip ; le démarrage à froid de l'**image** n'est pas mesuré ;
- le flux à travers **CloudFront** ;
- une réponse d'un **vrai modèle** et une annulation sur AWS.

## Options écartées

| Option | Motif |
|---|---|
| Garder ECS/Fargate | Environ 210 USD par mois à vide, et plus de 1 400 lignes de Terraform à maintenir, pour un trafic encore nul |
| Garder les deux plateformes derrière un choix de configuration | Double les tests et les droits IAM. Le code ECS reste dans l'historique Git (commit `c5cf66f`) |
| App Runner | Ne supprime ni le coût permanent ni la question du registre partagé |
| Appeler AgentCore Runtime directement depuis le navigateur | Contredit `V2-ADR-001` : les contrôles applicatifs disparaissent |

## Conséquences

### Positives

- coût fixe proche de zéro ; ni VPC, ni ALB, ni NAT, ni certificat interne ;
- le tronçon en clair entre la passerelle et l'ALB disparaît ;
- le plafond de 29 s de la passerelle ne coupe plus les réponses ;
- le chemin V2 se déploie dans un compte vide, sans quota à relever.

### Négatives ou contraintes

- **Lambda facture l'attente.** Une réponse de 30 s à 1 Go coûte environ 0,0005 USD. Au-delà
  d'environ 420 000 réponses par mois, ECS redevient moins cher.
- **Une conversation occupe une exécution.** Le quota « Concurrent executions » du compte borne donc
  les conversations simultanées. Il peut être très bas sur un compte récent : à vérifier dans
  Service Quotas avant d'ouvrir l'accès.
- **Le premier message après une période calme attend le démarrage à froid.**
- **15 minutes au plus par réponse.** Un traitement plus long devra devenir asynchrone.
- **La collecte de traces par conteneur annexe** (`V2-ADR-008`) ne s'applique plus telle quelle. Les
  journaux et métriques de Lambda la remplacent pour le MVP ; les traces distribuées restent à
  concevoir.
- **Les journaux utilisent le chiffrement de CloudWatch Logs.** La clé dédiée devient optionnelle
  (`logs_kms_key_arn`).
- **Une ressource privée** (base dans un VPC) imposerait de rattacher la fonction à ce VPC.

### Quand revoir cette décision

Trafic durable au-dessus de 400 000 réponses par mois, réponses de plus de 15 minutes, ou démarrage
à froid jugé gênant malgré une capacité provisionnée.

## Impact sur le corpus

- `V2-ADR-007` passe à l'état `Superseded`.
- `V2-LLD-001` indique, section par section, ce qui reste applicable. Sa réécriture complète suivra
  le premier déploiement réussi.
- Les autres documents qui citent « ECS » ou « tâche » pour désigner le service FastAPI se lisent
  « fonction Lambda ».
- L'ingestion applicative de la V3 (`V2-ADR-004`, `V2-ADR-019`) devra choisir sa plateforme : elle ne
  peut plus supposer un cluster ECS existant.
- Le rôle de déploiement du socle conserve des droits liés à ECS, devenus inutiles. À retirer lors
  de la prochaine application de `infra/bootstrap`.

## Références

- `V2-ADR-001`, `V2-ADR-007`, `V2-ADR-011`, `V2-ADR-016`, `V2-ADR-020`, `V2-LLD-001` ;
- `infra/modules/fastapi_lambda`, `infra/modules/api_gateway_v2_ingress` ;
- Amazon API Gateway — réponses diffusées pour les intégrations proxy ;
- AWS Lambda — réponse diffusée et quotas ;
- AWS Lambda Web Adapter — mode `response_stream`.
