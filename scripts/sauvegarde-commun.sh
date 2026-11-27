# Fonctions partagées par sauvegarder.sh, restaurer.sh et verifier-sauvegarde.sh.
# À sourcer, pas à exécuter.
# shellcheck shell=bash
#
# Le dépôt Restic est unique par hôte : operateur/sauvegarde.env le décrit
# (RESTIC_REPOSITORY, RESTIC_PASSWORD et les identifiants du stockage). Chaque
# client y a ses instantanés sous --host <client>.
#
# Un instantané contient :
#   /sauvegarde/postgres/dumpall.sql   pg_dumpall de toute l'instance PostgreSQL
#   /sauvegarde/volumes/<volume>/      volumes Docker du client, sauf ceux ci-dessous
#   /sauvegarde/client/                clients/<nom>/ : .env, compose.yaml, marque/

RESTIC_IMAGE=restic/restic:0.20.0

# Volumes jamais copiés tels quels : postgres est sauvegardé par pg_dumpall, les
# autres sont du dérivé reconstruit au démarrage (règle 3 de l'oignon) :
# agent-cles est réécrit par agent-compte-odoo, hermes ne tient que mémoire et
# sessions de l'agent.
VOLUMES_EXCLUS="postgres agent-cles hermes"

racine=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
config_sauvegarde=$racine/operateur/sauvegarde.env

if [ ! -f "$config_sauvegarde" ]; then
    echo "$config_sauvegarde manquant : voir « Sauvegarder » dans docs/creer-une-instance.md" >&2
    exit 1
fi

# Dépôt sur un chemin local de l'hôte : monté au même chemin dans le conteneur.
depot=$(sed -n 's/^RESTIC_REPOSITORY=//p' "$config_sauvegarde")
montage_depot=()
case $depot in
    /*) montage_depot=(--volume "$depot:$depot") ;;
esac

# restic [option docker...] -- [argument restic...]
restic() {
    local docker=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
        docker+=("$1")
        shift
    done
    shift
    docker run --rm --interactive --env-file "$config_sauvegarde" \
        --volume pme-restic-cache:/root/.cache/restic "${montage_depot[@]}" \
        "${docker[@]}" "$RESTIC_IMAGE" "$@"
}

# Projet Compose d'un client, lu dans son .env.
projet_compose() {
    sed -n 's/^COMPOSE_PROJECT_NAME=//p' "$racine/clients/$1/.env"
}

# Volumes sauvegardés d'un projet, un par ligne : « nom-docker nom-court ».
volumes_sauvegardes() {
    local nom court
    docker volume ls --quiet --filter "label=com.docker.compose.project=$1" |
        while read -r nom; do
            court=$(docker volume inspect --format '{{index .Labels "com.docker.compose.volume"}}' "$nom")
            case " $VOLUMES_EXCLUS " in
                *" $court "*) ;;
                *) echo "$nom $court" ;;
            esac
        done
}
