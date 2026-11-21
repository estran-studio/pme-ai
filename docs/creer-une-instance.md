# Créer une instance

Une instance est un client : ses conteneurs, ses volumes et ses secrets, dans `clients/<nom>/`. Un hôte en porte autant qu'on veut, derrière un seul Traefik (le plan opérateur). Ce guide suit le chemin parcouru pour l'instance `estran`, décrite à la fin.

## 1. Préparer l'hôte (une fois)

**Prérequis.** Docker avec Compose et `openssl`. Éprouvé avec Docker 26.1 et Compose 2.26 sur Debian 13, et avec Compose 5.1 sur macOS. Le dépôt doit être sur l'hôte.

**Choisir un domaine.** Chaque client sert trois noms sous son domaine : `odoo.<domaine>`, `agents.<domaine>` et `sso.<domaine>`. Le HTTPS est obligatoire, parce que la connexion unique passe par OpenID Connect et que Hermes le refuse en `http`. Le domaine doit donc être dans une zone DNS publique, même si l'hôte ne l'est pas.

**Écrire `operateur/.env`.** Deux cas :

Hôte privé (VPN, réseau interne) : certificats Let's Encrypt par défi DNS. Les ports prennent l'adresse privée de l'hôte, pour ne rien ouvrir ailleurs.

```sh
COMPOSE_FILE=compose.yaml:tls-dns.yaml
PORT_HTTP=100.64.0.2:80
PORT_HTTPS=100.64.0.2:443
ACME_EMAIL=ops@exemple.ca
ACME_DNS_FOURNISSEUR=cloudflare
CF_DNS_API_TOKEN=...
```

Chez Cloudflare, le jeton se crée avec le modèle « Modifier le DNS de la zone », limité à la zone du domaine. Pour le poser sans qu'il passe par l'historique du shell :

```sh
ssh <hôte> 'read -rs T; echo CF_DNS_API_TOKEN=$T >> ~/pme-ai/operateur/.env'
```

Un autre fournisseur DNS se choisit avec `ACME_DNS_FOURNISSEUR` et ses propres variables, selon la documentation de Traefik ; seul Cloudflare a été éprouvé.

Hôte joignable d'Internet sur le port 443 : certificats par défi TLS-ALPN.

```sh
COMPOSE_FILE=compose.yaml:tls.yaml
ACME_EMAIL=ops@exemple.ca
```

Cette variante n'a été vérifiée que pour le routage, pas pour une vraie émission de certificat.

**Démarrer le plan opérateur.**

```sh
cd operateur
docker compose up --detach --wait
```

## 2. Créer le client

**Enregistrements DNS.** Trois enregistrements A, `odoo`, `agents` et `sso` sous le domaine du client, vers l'adresse où Traefik écoute. Pour un hôte privé, c'est son adresse privée : les noms se résolvent partout, mais ne répondent que depuis le réseau privé. Chez Cloudflare, sans proxy (« DNS seulement »).

**Dossier du client.**

```sh
scripts/nouveau-client.sh acme bureau.acme.ca 5-agents
```

Le dernier argument est le forfait : `1-coeur` pour Odoo seul, `5-agents` pour Odoo et les agents. Le script crée `clients/acme/compose.yaml`, qui inclut ces anneaux, et `clients/acme/.env`, avec des secrets neufs.

**Compléter `clients/acme/.env`.**

| Variable | À mettre |
|---|---|
| `ADMIN_COURRIEL` | Courriel de l'administrateur. C'est son identifiant dans Authentik et dans Odoo ; lu à la création seulement. |
| `ODOO_MODULES` | Modules Odoo à installer. Un module ajouté plus tard est installé au démarrage suivant. |
| `ODOO_LANGUE`, `ODOO_PAYS` | Fixés à la création de la base ; le pays choisit le plan comptable. |
| `ENTREPRISE_NOM`, `ENTREPRISE_DESCRIPTION` | Le nom tel qu'il s'affiche (Odoo, site web, Authentik, agents), par exemple `estran` ; la description sert aux agents, par exemple `"studio, Québec, Canada"`. |
| `MODELES_FOURNISSEUR`, `MODELE` | `custom` avec `MODELES_URL` et `MODELES_CLE` pour une passerelle compatible OpenAI, ou `openai-codex` pour un compte ChatGPT (voir l'étape 3). |
| `AGENT_ODOO_GROUPES` | Groupes Odoo du compte de service des agents : ce qu'ils peuvent lire. |
| `AGENT_ODOO_MODELES_ECRITURE` | Vide : agents en lecture seule. Sinon les modèles où ils créent des brouillons, par exemple `crm.lead,sale.order`. |

**Logo.** Déposer le logo dans `clients/acme/marque/logo.png` : PNG, de préférence sur fond transparent. Voir « La marque » plus bas.

**Démarrer.**

```sh
cd clients/acme
docker compose up --detach --wait --build
```

Le premier démarrage prend quelques minutes : construction des images d'Odoo et du serveur MCP, migrations d'Authentik (3 minutes sur un VPS), création de la base Odoo, des applications dans Authentik, du compte de service et des profils d'agents. Tout est rejoué sans effet aux démarrages suivants, et Traefik demande les certificats à la première apparition des noms.

## 3. Première connexion

**Mot de passe de l'administrateur.** Le compte `akadmin` existe dans Authentik avec le courriel `ADMIN_COURRIEL`. Le plus simple est de lui donner tout de suite un mot de passe choisi ; la commande le demande deux fois sans l'afficher :

```sh
docker compose exec authentik-server ak changepassword akadmin
```

Sinon, le mot de passe initial est `AUTHENTIK_BOOTSTRAP_PASSWORD` dans le `.env` : la valeur seule, sans le nom de la variable. Elle ne sert qu'à la création du compte et n'est plus à jour après un changement.

**Se connecter.** Ouvrir `https://sso.<domaine>` et entrer `akadmin` ou le courriel. La session vaut ensuite pour :

- `https://agents.<domaine>`, qui renvoie de lui-même vers Authentik ;
- `https://odoo.<domaine>`, par le bouton « Se connecter avec le compte de l'entreprise ». Le formulaire courriel et mot de passe au-dessus vérifie le mot de passe local d'Odoo (`ODOO_ADMIN_PASSWORD`), gardé en secours si Authentik est en panne.

**Modèle des agents, si `MODELES_FOURNISSEUR=openai-codex`.** Hermes ouvre sa propre session sur le compte ChatGPT, conservée dans son volume :

```sh
docker compose exec hermes hermes auth add openai-codex --type oauth --no-browser
```

La commande affiche une adresse et un code à entrer dans un navigateur. Ne pas y copier le login d'un autre outil : le jeton de rafraîchissement est à usage unique, et le partager finit par déconnecter l'un des deux.

**Essayer un agent.** Dans la webapp, choisir le profil `finance` et demander le résumé de trésorerie. En ligne de commande :

```sh
docker compose exec hermes hermes -p finance chat -q "Donne-moi le résumé de trésorerie."
```

## 4. Vérifier

```sh
scripts/verifier-oignon.sh acme
```

Arrête chaque anneau à tour de rôle et échoue si un anneau plus central cesse d'être sain. L'instance est interrompue quelques minutes.

## 5. Faire vivre l'instance

- **Ajouter une personne.** La créer dans Authentik (Annuaire → Utilisateurs), puis dans Odoo avec le même courriel comme identifiant, et relancer `docker compose up --detach` : Odoo relie ses utilisateurs internes à leur compte Authentik au démarrage, par le courriel. Pour les agents, le compte Authentik suffit, et tout compte admis y a les mêmes droits.
- **Changer un réglage.** Modifier `clients/<nom>/.env`, puis `docker compose up --detach --wait`.
- **Modifier le prompt d'un agent.** Les fichiers de `anneaux/5-agents/profils/` sont réécrits dans Hermes à chaque démarrage : ils se modifient dans le dépôt, pour tous les clients.
- **Changer le nom ou le logo.** Modifier `ENTREPRISE_NOM` ou remplacer `marque/logo.png`, puis `docker compose up --detach --wait`. Voir « La marque ».
- **Ajouter un module OCA.** Une ligne dans `anneaux/1-coeur/Dockerfile`, son nom dans `ODOO_MODULES`, puis `docker compose up --detach --wait --build`.
- **Mettre à jour la pile.** Mettre le dépôt à jour sur l'hôte, puis `docker compose up --detach --wait --build` dans le dossier du client.
- **Arrêter.** `docker compose down` garde les données. `docker compose down --volumes` les détruit : il n'y a pas encore de sauvegarde.

Les secrets d'un client ne vivent que dans `clients/<nom>/.env`, sur l'hôte, hors du dépôt : ce fichier est à sauvegarder à part.

## Instance en service : estran

| | |
|---|---|
| Hôte | VPS OVH, alias SSH `ovh`, dépôt dans `~/pme-ai` |
| Accès | Tailnet seulement : Traefik écoute sur `100.64.0.2`, ports 80 et 443 |
| Domaine | `bureau.estran.dev` (zone Cloudflare, enregistrements vers `100.64.0.2`) |
| Certificats | Let's Encrypt par défi DNS Cloudflare (`tls-dns.yaml`) |
| Forfait | `5-agents` : Odoo 19 (CRM, ventes, facturation, calendrier, contacts), Authentik, Hermes |
| Modèle | `openai-codex`, `gpt-5.6-luna` |
| Agents | Lecture seule sur Odoo |
| Marque | `estran`, logo repris de `https://estran.studio/logo.png` ; module `website` pas encore installé |

Le dépôt de l'hôte est une copie, pas un clone. Pour y pousser l'état local puis l'appliquer :

```sh
rsync -a --delete --exclude .git --exclude /clients/ --exclude /operateur/.env ./ ovh:pme-ai/
ssh ovh 'cd ~/pme-ai/clients/estran && docker compose up --detach --wait --build'
```

L'ancienne pile de cet hôte (Odoo 17, `gestion-ai`, profils d'entreprise de l'ancien Hermes) est archivée dans `~/archive-avant-pme-2026-11-21`.
