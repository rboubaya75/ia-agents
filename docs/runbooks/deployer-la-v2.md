# Déployer la V2

## Avant la première fois

1. Le socle du compte est appliqué et les deux secrets `AWS_ROLE_ARN` existent
   ([`infra/bootstrap/README.md`](../../infra/bootstrap/README.md)).
2. Dans Bedrock, région `eu-west-3`, le modèle Amazon Nova 2 Lite répond dans le *Playground*. Il ne
   demande aucune formalité, contrairement aux modèles Anthropic (`agentcore_model_id`).
3. Dans Service Quotas, le quota Lambda « Concurrent executions » dépasse 10 : chaque réponse en
   cours occupe une exécution.

## Déployer

**Actions → V2 Platform Deploy → Run workflow**

| Champ | Valeur |
|---|---|
| Branche | `migration/secure-agentcore-v2` |
| `deploy_mode` | `full` |
| `image_tag` | vide |
| `confirm_deploy` | coché |

Le workflow rejoue les contrôles, crée les dépôts d'images, construit les deux images, crée la
plateforme puis publie le front. L'adresse du chatbot figure dans le résumé du dernier job.

En cas d'échec, corriger puis relancer en `full` : ce qui existe déjà est conservé.

## Activer la recherche de vols

À faire une fois après le premier déploiement, puis après chaque *V2 Destroy*.

1. Créer un compte sur [serpapi.com](https://serpapi.com) et copier la clé API.
2. Console AWS, région Paris : **Secrets Manager → `wildrydes-test/flight-search/provider-key` →
   Retrieve secret value → Set secret value → Plaintext**. Remplacer tout le contenu par la clé
   seule, sans guillemets ni accolades, puis enregistrer.

La clé est prise en compte à la recherche suivante, sans redéploiement. Pour en changer, refaire
l'étape 2 : la nouvelle valeur s'applique en 5 minutes au plus.

## Créer un utilisateur

L'inscription publique est fermée. Dans la console AWS, **Cognito → `wildrydes-test-users` → Users →
Create user** : adresse e-mail marquée comme vérifiée, mot de passe temporaire envoyé par e-mail.
Il est valable 3 jours et se change à la première connexion.

## Vérifier

1. Ouvrir l'adresse du chatbot et se connecter.
2. Demander « Quels sont mes voyages ? » : l'agent répond, même si la liste est vide.
3. Demander un vol daté : l'agent cite des prix et donne un lien vers les résultats.
4. Annuler une réponse en cours : l'affichage s'arrête en une à deux secondes.

En cas d'erreur, lire dans CloudWatch `/aws/lambda/wildrydes-test-fastapi`, puis les groupes
`/aws/bedrock-agentcore/runtimes/`.

## Tout détruire

**Actions → V2 Destroy → Run workflow**, même branche :

1. `plan` pour lire ce qui sera supprimé, sans rien toucher ;
2. `destroy`, avec `confirm_destroy` coché.

Lancée pendant un déploiement, la destruction attend sa fin.

Les données partent avec : voyages, mémoire de l'agent et comptes utilisateurs. Le socle du compte
et l'état Terraform restent.
