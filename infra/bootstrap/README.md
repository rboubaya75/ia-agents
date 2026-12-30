# Socle du compte AWS

À appliquer **une seule fois**, depuis un poste, avec un profil administrateur du nouveau
compte. La CI ne l'exécute jamais : elle ne peut pas créer le rôle qu'elle utilise.

Il crée le bucket d'état Terraform, le fournisseur OIDC de GitHub et deux rôles pour la CI.

| Rôle | Utilisé par | Droits |
|---|---|---|
| `ia-agents-ci-plan` | jobs sans environnement, branches V1 et V2 | lecture, publication des images du projet |
| `ia-agents-ci-apply` | jobs de l'environnement GitHub `test` | `PowerUserAccess`, IAM limité à `wildrydes-test-*` |

## 1. Appliquer

```bash
export AWS_PROFILE=<profil-du-nouveau-compte>
aws sts get-caller-identity          # vérifier le compte

cd infra/bootstrap
terraform init
terraform apply -var="aws_account_id=<compte-à-12-chiffres>"
```

Terraform refuse de continuer si le profil vise un autre compte.

## 2. Configurer GitHub

Le secret porte **le même nom aux deux niveaux** : dans un job lié à l'environnement `test`, la
valeur de l'environnement l'emporte sur celle du dépôt.

| Où | Secret | Valeur (sortie Terraform) |
|---|---|---|
| Settings → Secrets and variables → Actions | `AWS_ROLE_ARN` | `repository_secret_aws_role_arn` |
| Settings → Environments → `test` | `AWS_ROLE_ARN` | `environment_secret_aws_role_arn` |

Sur l'environnement `test`, activer aussi :

- **Deployment branches** : seulement `migration/secure-agentcore-v1` et `migration/secure-agentcore-v2`.
  Sans cette règle, n'importe quelle branche du dépôt peut prendre le rôle d'apply.
- **Required reviewers** : une approbation avant chaque apply.

## 3. Conserver l'état du socle

L'état du socle reste sur le poste, dans `terraform.tfstate`, que git ignore. Pour ne pas le perdre,
le copier dans le bucket :

```bash
aws s3 cp terraform.tfstate s3://ia-agents-tfstate-8d40a4df/ia-agents/bootstrap/terraform.tfstate
```

## Limites connues

- **Le rôle d'apply reste puissant.** Il peut écrire la politique d'un rôle `wildrydes-test-*` puis le
  confier à une Lambda, donc élargir ses propres droits. Seule une *permissions boundary* sur les
  rôles applicatifs fermerait ce chemin. À faire avant la production.
- **Les pull requests ne peuvent pas prendre de rôle.** Le plan Terraform des PR vers la V1 échouera
  à l'authentification. C'est voulu : le dépôt est public.
- **`test-v1-security-negative.yml`** lit un secret de test. Le rôle de plan n'en a pas le droit ; il
  faudra l'autoriser sur ce seul secret quand ce test sera rejoué.
- **Aucun verrou d'état.** `use_lockfile` exige Terraform 1.10, or les workflows sont figés en 1.9.0.
