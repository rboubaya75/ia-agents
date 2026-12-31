# V2-ADR-023 — Recherche de vols en ligne

- **Statut :** Accepted
- **Branche cible :** `migration/secure-agentcore-v2`
- **Gate :** V2-G1
- **Dépendances :** `V2-ADR-006`, `V2-ADR-008`, `V2-ADR-022`

## Contexte

Les premiers essais du chatbot ont montré qu'un assistant de voyage sans accès à des données réelles
ne rend pas le service attendu. Interrogé sur un vol Paris–Sétif « mardi prochain », il a proposé un
lundi, donné un mauvais code d'aéroport et renvoyé l'utilisateur vers des comparateurs. À une autre
question, il a illustré sa réponse par un vol et un prix inventés.

## Décision

1. **Un outil `search_flights`**, en lecture seule, s'ajoute à la Gateway AgentCore. Une Lambda
   dédiée l'exécute (`lambda/flight_search`).
2. **Le fournisseur du MVP est SerpApi**, qui restitue les résultats de Google Flights. Il est isolé
   dans un seul fichier : en changer ne touche ni l'agent, ni la Gateway, ni le front.
3. **Le modèle donne une ville et un pays, jamais un code d'aéroport.** La Lambda trouve les codes dans
   une table embarquée.
4. **L'agent ne cite que des vols renvoyés par l'outil.** Une recherche en échec est annoncée comme
   telle.
5. **Les jours de la semaine à venir figurent dans les consignes** de l'agent, qui les lit au lieu de
   les calculer.
6. **L'outil ne réserve rien.** Il fournit un lien vers la page de résultats.

## Sécurité et confidentialité

- Seuls le trajet, les dates, le nombre de voyageurs et la classe sortent d'AWS. L'agent n'envoie
  aucune identité à cet outil, et la Lambda refuse tout champ inattendu.
- La clé du fournisseur est déposée à la main dans Secrets Manager. Elle ne passe ni par le dépôt, ni
  par l'état Terraform, et n'apparaît dans aucun message d'erreur.
- Les journaux ne portent que l'issue, le nombre d'offres et la durée.

## Options écartées

| Option | Motif |
|---|---|
| Recherche web d'AgentCore | Renvoie des pages, pas des vols à une date donnée. Disponibilité à Paris non confirmée |
| Duffel dès maintenant | Le mode gratuit porte sur des données fictives ; la couverture d'Air Algérie reste à confirmer. Candidat pour un produit commercial |
| Skyscanner, Kiwi.com | Accès sur contrat ou sur invitation, avec une audience déjà établie |
| Amadeus Self-Service | Fermé en juillet 2026 |

## Conséquences

- L'offre gratuite limite le nombre de recherches par mois. Au-delà, l'agent annonce que la recherche
  est indisponible.
- SerpApi n'est pas un partenaire officiel de Google. **À remplacer par un fournisseur sous contrat
  avant tout usage commercial.**
- Pour un aller-retour, le prix est celui de l'ensemble, mais les horaires affichés sont ceux de
  l'aller. Le retour se choisit sur la page de résultats.
- Une réponse avec recherche prend plusieurs secondes de plus.
- `V2 Destroy` supprime aussi le secret : la clé est à déposer de nouveau après un déploiement complet.

## Références

- `lambda/flight_search`, `infra/modules/flight_search_lambda`,
  `infra/environments/test/flight_search.tf` ;
- `docs/runbooks/deployer-la-v2.md` ;
- SerpApi — Google Flights API.
