#!/usr/bin/env bash
# Remet un client dans l'état d'un instantané : base PostgreSQL et volumes
# sauvegardés. Les volumes dérivés (agents) sont gardés tels quels.
# Si clients/<nom>/ n'existe plus (nouvel hôte), il est d'abord restauré.
#
# DESTRUCTIF : les données actuelles du client sont remplacées.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=sauvegarde-commun.sh
. "$(dirname "$0")/sauvegarde-commun.sh"

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage : [OUI=1] scripts/restaurer.sh <client> [instantané]" >&2
    echo "  instantané : identifiant donné par « restic snapshots » (défaut : le plus récent)" >&2
    exit 64
fi

client=$1 instantane=${2:-latest}
dossier=$racine/clients/$client
client() { (cd "$dossier" && docker compose "$@"); }

# Instantané désigné, résolu une fois pour que toutes les étapes lisent le même.
ref=$(restic -- snapshots --host "$client" --tag pme --json "$instantane" |
    sed -n 's/.*"short_id":"\([0-9a-f]*\)".*/\1/p' | tail -n 1)
if [ -z "$ref" ]; then
    echo "aucun instantané « $instantane » pour $client" >&2
    exit 1
fi
echo "Instantané $ref"

if [ ! -f "$dossier/.env" ]; then
    echo "Restauration de clients/$client/"
    mkdir -p "$dossier"
    restic --volume "$dossier:/sauvegarde/client" --user "$(id -u):$(id -g)" \
        -- restore "$ref" --target / --include /sauvegarde/client --no-cache
fi
projet=$(projet_compose "$client")

if [ "${OUI:-}" != 1 ]; then
    printf 'Les données actuelles de %s seront remplacées. Taper le nom du client pour continuer : ' "$client"
    read -r reponse
    [ "$reponse" = "$client" ] || { echo "abandon" >&2; exit 1; }
fi

echo "Arrêt du client et effacement de sa base et de ses volumes sauvegardés"
client down
docker volume rm --force "${projet}_postgres" >/dev/null
while read -r nom _; do
    docker volume rm "$nom" >/dev/null
done < <(volumes_sauvegardes "$projet")

# Recrée les volumes, vides, sans rien démarrer.
client up --no-start

echo "Restauration des volumes"
montages=()
while read -r nom court; do
    montages+=(--volume "$nom:/sauvegarde/volumes/$court")
done < <(volumes_sauvegardes "$projet")
if [ ${#montages[@]} -gt 0 ]; then
    restic "${montages[@]}" -- restore "$ref" --target / --include /sauvegarde/volumes
fi

echo "Restauration de PostgreSQL"
client up --detach --wait postgres
# Le rôle postgres existe déjà dans une instance neuve : sa création est retirée
# du dump pour que la moindre autre erreur arrête la restauration.
restic -- dump "$ref" /sauvegarde/postgres/dumpall.sql |
    grep --invert-match --line-regexp 'CREATE ROLE postgres;' |
    client exec -T postgres psql --username postgres --dbname postgres \
        --quiet --set ON_ERROR_STOP=1 --output /dev/null

echo "Démarrage du client"
client up --detach --wait
echo "Client $client restauré depuis l'instantané $ref"
