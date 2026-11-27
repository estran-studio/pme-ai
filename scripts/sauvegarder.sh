#!/usr/bin/env bash
# Sauvegarde des clients dans le dépôt Restic de l'hôte (operateur/sauvegarde.env),
# puis application de la rétention. Sans argument : tous les clients de clients/.
# Le client reste en service : PostgreSQL est copié par pg_dumpall, puis les
# fichiers. Un fichier d'Odoo plus récent que le dump est sans effet : la base
# ne le référence pas encore.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=sauvegarde-commun.sh
. "$(dirname "$0")/sauvegarde-commun.sh"

if [ $# -eq 0 ]; then
    for env in "$racine"/clients/*/.env; do
        [ -f "$env" ] && set -- "$@" "$(basename "$(dirname "$env")")"
    done
fi
if [ $# -eq 0 ]; then
    echo "aucun client dans $racine/clients" >&2
    exit 1
fi

if ! restic -- cat config >/dev/null 2>&1; then
    echo "Création du dépôt Restic"
    restic -- init
fi

# Appelée sous `if` : set -e n'y joue pas, chaque étape vérifie son code.
sauvegarder() {
    local client=$1 dossier=$racine/clients/$1 projet travail montages=() nom court ok=0
    projet=$(projet_compose "$client")
    [ -n "$projet" ] || return 1

    # Le dump passe par un fichier pour que tout tienne dans un seul instantané.
    travail=$(mktemp -d) || return 1
    if (cd "$dossier" && docker compose exec -T postgres pg_dumpall --username postgres) \
        >"$travail/dumpall.sql"; then
        while read -r nom court; do
            montages+=(--volume "$nom:/sauvegarde/volumes/$court:ro")
        done < <(volumes_sauvegardes "$projet")

        restic --volume "$travail:/sauvegarde/postgres:ro" \
            --volume "$dossier:/sauvegarde/client:ro" "${montages[@]}" \
            -- backup --host "$client" --tag pme --quiet /sauvegarde || ok=1
    else
        ok=1
    fi
    rm -rf "$travail"
    return $ok
}

echecs=0
for client in "$@"; do
    echo "Sauvegarde de $client"
    if ! sauvegarder "$client"; then
        echo "ÉCHEC de la sauvegarde de $client" >&2
        echecs=$((echecs + 1))
    fi
done

# Rétention, pour tous les clients du dépôt.
restic -- forget --tag pme --group-by host --prune --quiet \
    --keep-daily 7 --keep-weekly 4 --keep-monthly 12

exit $((echecs > 0))
