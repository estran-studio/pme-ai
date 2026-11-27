# pme-ai

Suite de gestion auto-hébergée pour PME, déployée par client avec Docker Compose. L'architecture et ses règles sont décrites dans [docs/architecture-oignon.md](docs/architecture-oignon.md).

## Structure

```
operateur/            plan opérateur : Traefik, un seul par hôte
anneaux/0-donnees/    PostgreSQL, Authentik
anneaux/1-coeur/      Odoo Community et ses modules OCA
anneaux/5-agents/     Hermes, ses profils par rôle et son serveur MCP vers Odoo
clients/<nom>/        forfait et secrets d'un client (hors dépôt)
scripts/
```

Chaque `anneaux/*/compose.yaml` inclut (`include`) les anneaux dont il dépend, et seulement ceux-là. Un anneau est donc une application Compose complète avec tout ce qui est plus central, et Compose refuse qu'il référence un anneau extérieur. Le forfait d'un client est la liste des anneaux les plus extérieurs qu'il inclut.

## Démarrer

Le pas-à-pas complet, du DNS à la première connexion, est dans [docs/creer-une-instance.md](docs/creer-une-instance.md). En bref :

```sh
# une fois par hôte : écrire operateur/.env (ports, variante HTTPS), puis
(cd operateur && docker compose up --detach --wait)

# par client
scripts/nouveau-client.sh acme bureau.acme.ca 5-agents
# compléter clients/acme/.env, puis
(cd clients/acme && docker compose up --detach --wait --build)
```

Le HTTPS est requis : la connexion unique passe par OpenID Connect, que Hermes refuse sur un émetteur en `http`. Deux variantes, à activer par `COMPOSE_FILE` dans `operateur/.env` :

- `compose.yaml:tls.yaml` : Let's Encrypt par défi TLS-ALPN, pour un hôte joignable d'Internet sur le port 443 ;
- `compose.yaml:tls-dns.yaml` : Let's Encrypt par défi DNS, pour un hôte privé dont le domaine est dans une zone DNS publique.

Le premier démarrage crée les rôles PostgreSQL, la base Odoo avec ses modules, les applications dans Authentik, le compte de service de l'agent et les profils Hermes. Toutes ces étapes sont rejouées sans effet aux démarrages suivants.

## Un seul compte

Authentik (`sso.<domaine>`) exige TOTP ou WebAuthn à la première connexion. La session vaut ensuite pour Odoo et, si le compte appartient au groupe `Agents` ou `authentik Admins`, pour la webapp des agents.

- **Administrateur** : `ADMIN_COURRIEL` (ou `akadmin`), avec le mot de passe initial `AUTHENTIK_BOOTSTRAP_PASSWORD` du `.env` ou celui posé par `ak changepassword`. Créer des codes de secours dans les réglages du compte.
- **Ajouter une personne** : la créer dans Authentik, puis, pour Odoo, créer un utilisateur interne avec le même courriel dans Odoo. Le lien SSO se fait à la première connexion ; aucun compte Odoo n'est créé par SSO. L'ajouter au groupe `Agents` si nécessaire. Le groupe `Gestion des comptes` délègue la gestion des comptes Authentik au client ; il ne confère pas de droits d'administration Odoo.
- **Secours** : si Authentik est en panne, Odoo accepte `ADMIN_COURRIEL` avec `ODOO_ADMIN_PASSWORD` **et** un code TOTP tiré de `ODOO_ADMIN_TOTP` (voir [Créer une instance](docs/creer-une-instance.md#3-première-connexion)).

Odoo Community ne parle pas OpenID Connect : l'image d'Odoo (`anneaux/1-coeur/Dockerfile`) embarque le module OCA `auth_oidc`, tiré d'un commit épinglé, et `pme_sso` relie les comptes à l'identifiant Authentik stable. C'est aussi là que s'ajoutent d'autres modules OCA.

## La marque

Le nom et le logo de l'entreprise viennent du dossier du client : `ENTREPRISE_NOM` dans `clients/<nom>/.env` et `clients/<nom>/marque/logo.png`. Ils sont posés à chaque démarrage :

| Où | Nom | Logo |
|---|---|---|
| Odoo : société, page de connexion, en-têtes des documents | oui | oui |
| Odoo : site web (module `website`), tous les sites | oui | oui |
| Authentik : titre, logo et icône des pages de connexion | oui | oui |
| Agents : prompts des profils | oui | non |

Le dossier du client fait foi : un nom ou un logo changé dans Odoo ou Authentik est remplacé au démarrage suivant. Sans `logo.png`, Authentik reprend son propre logo et Odoo garde le dernier posé. La webapp des agents garde la marque de Hermes, qui ne se configure pas.

## Vérifier l'oignon

```sh
scripts/verifier-oignon.sh acme
```

Arrête chaque anneau du client à tour de rôle, de l'extérieur vers le centre, et échoue si un service d'un anneau plus central cesse d'être sain. Le client est interrompu pendant la vérification.

## Sauvegardes

```sh
scripts/installer-sauvegarde.sh 03:30     # une fois par hôte, après operateur/sauvegarde.env
scripts/verifier-sauvegarde.sh acme       # test de restauration, sans toucher au client
scripts/restaurer.sh acme                 # destructif : remet le dernier instantané
```

Restic, un dépôt chiffré par hôte, hors de l'hôte : chaque nuit, PostgreSQL (`pg_dumpall`), les volumes du client sauf ceux des agents (dérivés) et `clients/<nom>/`, secrets compris. Mise en place et reprise sur un nouvel hôte : [Créer une instance, étape 6](docs/creer-une-instance.md#6-sauvegarder).

## Les agents

Hermes sert un profil par fichier de `anneaux/5-agents/profils/` : `crm`, `finance`, `ops` et `rh`. Le fichier est le prompt du rôle ; il est réécrit à chaque démarrage, donc il se modifie dans le dépôt. On choisit le profil dans la webapp.

- Hermes n'a ni terminal, ni fichiers, ni exécution de code, ni accès web : `anneaux/5-agents/hermes.yaml` est monté en lecture seule comme configuration imposée (« managed scope »), qui l'emporte, pour tous les profils, sur celle que l'agent peut modifier.
- Il atteint Odoo uniquement par le serveur MCP de `anneaux/5-agents/mcp-odoo/`, sous le compte `agent-ia`, sans mot de passe, dont les droits sont les groupes Odoo de `AGENT_ODOO_GROUPES`. C'est Odoo qui refuse ce qui dépasse.
- Le serveur MCP est en lecture seule tant que `AGENT_ODOO_MODELES_ECRITURE` est vide. Sinon il crée et modifie sur ces seuls modèles, n'expose aucune action de validation et refuse toute écriture du champ `state` : ce que l'agent crée reste en brouillon.
- Seuls les membres du groupe `Agents` ou les administrateurs Authentik ouvrent la webapp. Tous ont les mêmes droits sur les agents.
- Le fournisseur de modèles se choisit par client avec `MODELES_FOURNISSEUR` : `custom` pour une passerelle compatible OpenAI (`MODELES_URL`, `MODELES_CLE`), ou un fournisseur à connexion comme `openai-codex` (compte ChatGPT). Dans ce cas, se connecter une fois avec `docker compose exec hermes hermes auth add openai-codex` : Hermes ouvre sa propre session, conservée dans son volume. Ne pas y copier le login d'un autre outil : le jeton de rafraîchissement est à usage unique.

## Pas encore là

- Anneaux 2 (Nextcloud), 3 (vitrine, Chatwoot, Umami) et 4 (automatisation).
- Codes de secours Authentik à inscrire manuellement pour les comptes déjà en service.
- Un modèle par profil : tous les profils partagent `MODELE`.
- Supervision, alertes en cas d'échec de sauvegarde, WireGuard, Coolify.
