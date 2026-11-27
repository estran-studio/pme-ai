#!/usr/bin/env bash
# Crée clients/<nom>/ : un compose.yaml qui inclut les anneaux du forfait et un
# .env avec des secrets neufs. Le client s'opère ensuite avec `docker compose`
# depuis ce dossier.
set -euo pipefail

usage() {
    cat >&2 <<'EOF'
usage : scripts/nouveau-client.sh <nom> <domaine> [anneau...]

  nom      lettres minuscules, chiffres et tirets ; sert de nom de projet Compose
  domaine  domaine du client ; sert odoo.<domaine>, sso.<domaine> et agents.<domaine>
  anneau   anneaux les plus extérieurs du forfait (défaut : 1-coeur) ;
           chacun inclut déjà ceux dont il dépend
EOF
    exit 64
}

[ $# -ge 2 ] || usage
nom=$1 domaine=$2
shift 2
[ $# -gt 0 ] || set -- 1-coeur

racine=$(cd "$(dirname "$0")/.." && pwd)
dossier=$racine/clients/$nom

if ! [[ $nom =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
    echo "nom invalide : $nom" >&2
    usage
fi
if [ -e "$dossier" ]; then
    echo "$dossier existe déjà" >&2
    exit 1
fi
for anneau in "$@"; do
    if [ ! -f "$racine/anneaux/$anneau/compose.yaml" ]; then
        echo "anneau inconnu : $anneau" >&2
        exit 1
    fi
done

secret() { openssl rand -hex 24; }

# Logo de l'entreprise : déposer marque/logo.png (voir docs/creer-une-instance.md).
mkdir -p "$dossier/marque"

{
    echo "# Forfait de $nom : anneaux les plus extérieurs."
    echo "include:"
    for anneau in "$@"; do
        echo "  - ../../anneaux/$anneau/compose.yaml"
    done
} >"$dossier/compose.yaml"

(umask 077 && cat >"$dossier/.env" <<EOF
COMPOSE_PROJECT_NAME=pme-$nom
CLIENT=$nom
DOMAINE=$domaine

# Entreprise : son nom est posé dans Odoo et Authentik à chaque démarrage, avec
# le logo de marque/logo.png s'il existe. La description sert aux agents.
ENTREPRISE_NOM=$nom
ENTREPRISE_DESCRIPTION=

# Compte unique de l'administrateur : ce courriel et AUTHENTIK_BOOTSTRAP_PASSWORD
# ouvrent Authentik, Odoo et les agents. Lus à la création seulement.
ADMIN_COURRIEL=admin@$domaine
AUTHENTIK_BOOTSTRAP_PASSWORD=$(secret)

# Anneau 0 · Données + identité
POSTGRES_PASSWORD=$(secret)
AUTHENTIK_SECRET_KEY=$(secret)
AUTHENTIK_DB_PASSWORD=$(secret)

# Anneau 1 · Cœur métier
ODOO_DB_PASSWORD=$(secret)
# Connexion locale de l'administrateur Odoo, en secours si Authentik est en panne :
# ce mot de passe, puis un code TOTP tiré de ce secret (voir docs/creer-une-instance.md).
ODOO_ADMIN_PASSWORD=$(secret)
ODOO_ADMIN_TOTP=$(openssl rand -hex 20)
ODOO_SSO_SECRET=$(secret)
# Fixés à la création de la base ; le pays choisit le plan comptable.
ODOO_LANGUE=fr_CA
ODOO_PAYS=CA
ODOO_MODULES="crm sale_management account stock website"

# Anneau 5 · Agents IA
# À remplir avant de démarrer l'anneau 5 : le fournisseur de modèles de Hermes.
# custom : passerelle compatible OpenAI, avec MODELES_URL et MODELES_CLE.
# openai-codex : compte ChatGPT, sans URL ni clé ; se connecter une fois avec
#   docker compose exec hermes hermes auth add openai-codex
MODELES_FOURNISSEUR=custom
MODELES_URL=
MODELES_CLE=
MODELE=
HERMES_API_KEY=$(secret)
# Droits du compte de service agent-ia dans Odoo (identifiants XML de groupes).
AGENT_ODOO_GROUPES=sales_team.group_sale_salesman_all_leads,account.group_account_readonly
# Modèles où l'agent peut créer et modifier, toujours en brouillon et dans les
# limites des groupes ci-dessus (ex. crm.lead,res.partner). Vide : lecture seule.
AGENT_ODOO_MODELES_ECRITURE=
EOF
)

echo "Client créé : $dossier"
echo "Démarrer : cd clients/$nom && docker compose up --detach --wait"
