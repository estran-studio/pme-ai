#!/usr/bin/env bash
# Test de restauration, sans toucher au client en service : l'instantané le plus
# récent est chargé dans une instance PostgreSQL jetable, puis comparé à son
# propre contenu. Échoue si :
#   - le dépôt Restic est abîmé (vérification d'un échantillon des données) ;
#   - le dump ne se recharge pas sans erreur ;
#   - la base Odoo ou celle d'Authentik est vide ;
#   - un fichier joint référencé par Odoo manque dans l'instantané.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=sauvegarde-commun.sh
. "$(dirname "$0")/sauvegarde-commun.sh"

# Sans argument : chaque client de clients/, l'un après l'autre.
if [ $# -eq 0 ]; then
    echecs=0
    for env in "$racine"/clients/*/.env; do
        [ -f "$env" ] || continue
        "$0" "$(basename "$(dirname "$env")")" || echecs=$((echecs + 1))
    done
    exit $((echecs > 0))
fi
if [ $# -ne 1 ]; then
    echo "usage : scripts/verifier-sauvegarde.sh [client]" >&2
    exit 64
fi
client=$1

echo "Intégrité du dépôt (échantillon de 5 % des données)"
restic -- check --read-data-subset 5% --quiet

ref=$(restic -- snapshots --host "$client" --tag pme --json latest |
    sed -n 's/.*"short_id":"\([0-9a-f]*\)".*/\1/p' | tail -n 1)
if [ -z "$ref" ]; then
    echo "aucun instantané pour $client" >&2
    exit 1
fi
echo "Instantané $ref"

# PostgreSQL jetable, sans réseau, détruit en sortant.
pg=pme-verification-$client-$$
docker run --detach --rm --name "$pg" --network none \
    --env POSTGRES_HOST_AUTH_METHOD=trust postgres:17 >/dev/null
trap 'docker rm --force "$pg" >/dev/null' EXIT
# Par TCP : pendant son initialisation, l'image ne sert que le socket local.
until docker exec "$pg" pg_isready --host 127.0.0.1 --username postgres --quiet 2>/dev/null; do sleep 1; done

psql() { docker exec --interactive "$pg" psql --username postgres --quiet --no-psqlrc "$@"; }

echo "Rechargement du dump"
restic -- dump "$ref" /sauvegarde/postgres/dumpall.sql |
    grep --invert-match --line-regexp 'CREATE ROLE postgres;' |
    psql --dbname postgres --set ON_ERROR_STOP=1 --output /dev/null

compter() { psql --dbname "$1" --tuples-only --no-align --command "SELECT count(*) FROM $2"; }
utilisateurs_odoo=$(compter odoo res_users)
utilisateurs_authentik=$(compter authentik authentik_core_user)
echo "Odoo : $utilisateurs_odoo utilisateurs ; Authentik : $utilisateurs_authentik utilisateurs"
[ "$utilisateurs_odoo" -gt 0 ] && [ "$utilisateurs_authentik" -gt 0 ]

echo "Fichiers joints d'Odoo"
references=$(psql --dbname odoo --tuples-only --no-align --command \
    "SELECT DISTINCT store_fname FROM ir_attachment WHERE store_fname IS NOT NULL" | sort)
presents=$(restic -- ls "$ref" /sauvegarde/volumes/odoo/filestore/odoo --recursive |
    sed -n 's|^/sauvegarde/volumes/odoo/filestore/odoo/||p' | sort)
manquants=$(comm -23 <(echo "$references") <(echo "$presents") | grep -c . || true)
echo "  $(grep -c . <<<"$references") référencés, $manquants manquants"
[ "$manquants" -eq 0 ]

echo "ok : l'instantané $ref de $client se restaure"
