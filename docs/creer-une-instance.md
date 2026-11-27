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
| `ODOO_ADMIN_TOTP` | Secret hexadécimal de 20 octets, créé par `nouveau-client.sh`. Ne pas le changer sans reconfigurer l'application TOTP de secours. |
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

**Second facteur.** À la première connexion sur `https://sso.<domaine>`, Authentik exige de configurer une application TOTP ou une clé d'accès/WebAuthn. Ensuite, dans les réglages du compte (Appareils MFA), créer les codes de secours et les conserver hors de l'hôte. Le groupe `Gestion des comptes` permet de déléguer à un administrateur du client la création des utilisateurs et la gestion des groupes Authentik, sans lui donner les droits superutilisateur ni la gestion des appareils MFA. L'opérateur ajoute cet administrateur au groupe une seule fois ; cette délégation ne confère aucun droit dans Odoo. Les comptes du groupe `Agents` (ou `authentik Admins`) accèdent aux agents ; les autres reçoivent un refus. Aucun droit n'est attribué automatiquement aux nouveaux comptes.

**Se connecter.** Ouvrir `https://sso.<domaine>` et entrer `akadmin` ou le courriel. La session vaut ensuite pour :

- `https://agents.<domaine>` si le compte appartient au groupe `Agents` ;
- `https://odoo.<domaine>`, par le bouton « Se connecter avec le compte de l'entreprise », si le compte a déjà un utilisateur interne Odoo avec le même courriel. Odoo lie le compte à son identifiant Authentik stable à la première connexion ; aucun redémarrage n'est nécessaire et les comptes Authentik inconnus ne créent pas de compte Odoo.

**Secours Odoo.** Le formulaire courriel/mot de passe local (`ODOO_ADMIN_PASSWORD`) fonctionne même si Authentik tombe ; il exige alors aussi un code de l'application TOTP du compte administrateur Odoo. Pour y ajouter le secret créé dans `.env`, imprimer l'URI sur le terminal de l'opérateur, puis l'ajouter à l'application TOTP :

```sh
docker compose run --rm --no-deps --entrypoint python3 odoo-init -c 'import os,base64,urllib.parse; e=os.environ; print("otpauth://totp/"+urllib.parse.quote(e["ENTREPRISE_NOM"]+": Odoo secours/"+e["ADMIN_COURRIEL"])+"?secret="+base64.b32encode(bytes.fromhex(e["ODOO_ADMIN_TOTP"])).decode()+"&issuer="+urllib.parse.quote(e["ENTREPRISE_NOM"]+": Odoo secours"))'
```

Cette URI est un secret. Ne pas la copier dans une commande shell ni dans un journal partagé. Odoo ne redemande pas ce code après une connexion Authentik, qui a déjà imposé son propre second facteur.

**Perte de l'appareil MFA Authentik.** Utiliser un code de secours. Si tous les facteurs et codes sont perdus, l'opérateur disposant de l'accès au VPS peut désactiver le facteur perdu dans Authentik, puis faire réinscrire la personne. Le gestionnaire de comptes du client ne peut pas le faire. Si l'administrateur Odoo perd son application TOTP de secours, restaurer son secret `ODOO_ADMIN_TOTP` à partir du `.env` sauvegardé et réinscrire l'application.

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

- **Ajouter une personne.** Le gestionnaire du client la crée dans Authentik (Annuaire → Utilisateurs), choisit son mot de passe et, si nécessaire, l'ajoute au groupe `Agents`. Pour Odoo, un administrateur **Odoo** doit aussi la créer comme utilisateur interne avec le même courriel ; le lien s'établit au premier SSO sans redémarrage. Un utilisateur Authentik sans compte Odoo est refusé par Odoo.
- **Changer un réglage.** Modifier `clients/<nom>/.env`, puis `docker compose up --detach --wait`.
- **Modifier le prompt d'un agent.** Les fichiers de `anneaux/5-agents/profils/` sont réécrits dans Hermes à chaque démarrage : ils se modifient dans le dépôt, pour tous les clients.
- **Changer le nom ou le logo.** Modifier `ENTREPRISE_NOM` ou remplacer `marque/logo.png`, puis `docker compose up --detach --wait`. Voir « La marque ».
- **Ajouter un module OCA.** Une ligne dans `anneaux/1-coeur/Dockerfile`, son nom dans `ODOO_MODULES`, puis `docker compose up --detach --wait --build`.
- **Mettre à jour la pile.** Mettre le dépôt à jour sur l'hôte, puis `docker compose up --detach --wait --build` dans le dossier du client.
- **Arrêter.** `docker compose down` garde les données. `docker compose down --volumes` les détruit ; seule la dernière sauvegarde permet alors de revenir en arrière.

## 6. Sauvegarder

Un dépôt [Restic](https://restic.readthedocs.io/) par hôte, chiffré, hors de l'hôte. Chaque client y a ses instantanés sous son nom (`--host <client>`). Un instantané contient :

- PostgreSQL entier (`pg_dumpall`) : bases d'Odoo et d'Authentik, rôles compris ;
- les volumes Docker du client : fichiers joints d'Odoo, médias d'Authentik, et ceux des anneaux à venir ;
- `clients/<nom>/` : `.env` (secrets), `compose.yaml`, `marque/`.

Le volume brut de PostgreSQL n'est pas copié, et ceux des agents (`hermes`, `agent-cles`) non plus : c'est du dérivé (règle 3). Après une restauration sur un nouvel hôte, les agents repartent sans mémoire, et un fournisseur à connexion comme `openai-codex` demande une nouvelle connexion. La liste est `VOLUMES_EXCLUS` dans `scripts/sauvegarde-commun.sh`.

**Écrire `operateur/sauvegarde.env` (une fois par hôte).** Il décrit le dépôt ; tout stockage reconnu par Restic convient. Avec Cloudflare R2 : créer un bucket, puis un jeton d'API R2 « Object Read & Write » limité à ce bucket, qui donne une clé d'accès et un secret. L'URL du dépôt est l'adresse « S3 API » affichée dans les réglages du bucket, nom du bucket compris, précédée de `s3:`.

```sh
RESTIC_REPOSITORY=s3:https://<id-du-compte>.r2.cloudflarestorage.com/<bucket>
RESTIC_PASSWORD=...
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=auto
```

Le mot de passe se génère sur l'hôte et les secrets s'y posent sans passer par l'historique du shell :

```sh
ssh -t <hôte> 'cd ~/pme-ai/operateur && umask 077 && read -r -p "URL du dépôt : " U && read -rs -p "Clé : " K && echo && read -rs -p "Secret : " S && echo && printf "RESTIC_REPOSITORY=%s\nRESTIC_PASSWORD=%s\nAWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\nAWS_DEFAULT_REGION=auto\n" "$U" "$(openssl rand -hex 24)" "$K" "$S" >sauvegarde.env'
```

**Copier tout `operateur/sauvegarde.env` dans un gestionnaire de mots de passe.** Le fichier ne se trouve pas dans les sauvegardes, puisqu'il sert à les ouvrir : sans `RESTIC_PASSWORD`, le dépôt est illisible, y compris pour l'opérateur.

**Planifier.**

```sh
scripts/installer-sauvegarde.sh 03:30
```

Installe deux minuteries systemd de l'utilisateur : la sauvegarde de tous les clients chaque jour à l'heure donnée (heure de l'hôte), suivie de la rétention (7 quotidiennes, 4 hebdomadaires, 12 mensuelles), et le test de restauration de chacun le dimanche à midi. Le premier passage crée le dépôt. L'utilisateur doit avoir `linger` (`loginctl enable-linger`), sans quoi les minuteries ne tournent qu'en session ouverte. Les résultats sont dans `journalctl --user -u pme-sauvegarde -u pme-verification` : un échec n'alerte encore personne.

**À la main.**

| Commande | Effet |
|---|---|
| `scripts/sauvegarder.sh [client...]` | Sauvegarde les clients donnés, ou tous, sans les arrêter ; puis applique la rétention. |
| `scripts/verifier-sauvegarde.sh [client]` | Test de restauration : vérifie un échantillon du dépôt, recharge le dump le plus récent dans un PostgreSQL jetable, et échoue si une base est vide ou si un fichier joint d'Odoo manque. Ne touche pas au client. |
| `scripts/restaurer.sh <client> [instantané]` | **Destructif.** Remplace la base et les volumes sauvegardés du client par ceux de l'instantané (défaut : le plus récent), puis le redémarre. Demande de taper le nom du client ; `OUI=1` s'en dispense. |

Pour lister les instantanés : `source scripts/sauvegarde-commun.sh && restic -- snapshots`.

**Reprendre sur un nouvel hôte.** Préparer l'hôte (étape 1), y remettre `operateur/sauvegarde.env` depuis le gestionnaire de mots de passe, puis `scripts/restaurer.sh <client>` : sans `clients/<nom>/`, le script le restaure d'abord. Les enregistrements DNS sont à repointer si l'adresse change.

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
| Sauvegardes | Cloudflare R2, bucket `estran-backup` ; chaque jour à 03:30 UTC, test de restauration le dimanche à 12:00 UTC (minuteries `pme-sauvegarde` et `pme-verification`) |

Le dépôt de l'hôte est une copie, pas un clone. Pour y pousser l'état local puis l'appliquer :

```sh
rsync -a --delete --exclude .git --exclude /clients/ --exclude /operateur/.env --exclude /operateur/sauvegarde.env ./ ovh:pme-ai/
ssh ovh 'cd ~/pme-ai/clients/estran && docker compose up --detach --wait --build'
```

L'ancienne pile de cet hôte (Odoo 17, `gestion-ai`, profils d'entreprise de l'ancien Hermes) est archivée dans `~/archive-avant-pme-2026-11-21`.
