#!/usr/bin/env bash
# Vérifie la règle 1 de l'oignon sur un client démarré : arrêter un anneau ne
# casse aucun anneau plus central. Chaque anneau du client est arrêté à tour de
# rôle, de l'extérieur vers le centre, pendant qu'on observe les autres.
#
# L'autre moitié de la règle (un anneau ne référence rien d'extérieur à lui) n'a
# pas besoin de script : chaque anneaux/*/compose.yaml n'inclut que les anneaux
# dont il dépend, donc Compose refuse toute référence vers l'extérieur.
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "usage : [OBSERVATION=secondes] scripts/verifier-oignon.sh <client>" >&2
    exit 64
fi

racine=$(cd "$(dirname "$0")/.." && pwd)
dossier=$racine/clients/$1
# Assez long pour qu'un healthcheck (10 s × 3 essais) ait le temps de basculer.
observation=${OBSERVATION:-45}

client() { (cd "$dossier" && docker compose "$@"); }

# Compose écrit sa progression sur stderr : on ne la montre qu'en cas d'échec.
discret() {
    local sortie
    if ! sortie=$("$@" 2>&1); then
        echo "$sortie" >&2
        return 1
    fi
}

# Services d'un anneau et de tous ceux qu'il inclut.
fermeture() {
    docker compose --env-file "$dossier/.env" --file "$racine/anneaux/$1/compose.yaml" \
        config --services | sort
}

# Services de tous les anneaux plus centraux que $1 (numéro plus petit).
interieurs() {
    local anneau
    for anneau in $anneaux; do
        [ "$anneau" = "$1" ] && break
        fermeture "$anneau"
    done | sort -u
}

# Échoue si un des services donnés n'est pas en marche et sain. Un service
# terminé avec le code 0 est une tâche d'initialisation qui a fait son travail.
sains() {
    local etats service etat sante code ok=0
    etats=$(client ps --all --format '{{.Service}}|{{.State}}|{{.Health}}|{{.ExitCode}}')
    for service in "$@"; do
        IFS='|' read -r _ etat sante code <<<"$(grep "^$service|" <<<"$etats" || echo "$service|absent||")"
        case "$etat/$sante/$code" in
            running/healthy/* | running//* | exited//0) ;;
            *)
                echo "    $service : état=$etat santé=${sante:--} code=${code:--}" >&2
                ok=1
                ;;
        esac
    done
    return $ok
}

anneaux=$(cd "$racine/anneaux" && printf '%s\n' */ | tr -d / | sort)
vers_le_centre=$(sort -r <<<"$anneaux")
deployes=$(client config --services | sort)
echecs=0

discret client up --detach --wait

for anneau in $vers_le_centre; do
    dedans=$(interieurs "$anneau")
    # shellcheck disable=SC2046  # un mot par service
    set -- $(comm -12 <(comm -23 <(fermeture "$anneau") <(echo "$dedans")) <(echo "$deployes"))
    propres=$*
    # shellcheck disable=SC2046
    set -- $(comm -12 <(echo "$dedans") <(echo "$deployes"))
    [ -n "$propres" ] && [ $# -gt 0 ] || continue

    echo "Anneau $anneau arrêté ($propres)"
    # shellcheck disable=SC2086
    discret client stop $propres

    resultat="ok : $* sains pendant $observation s"
    fin=$((SECONDS + observation))
    while [ $SECONDS -lt $fin ]; do
        if ! sains "$@"; then
            resultat="ÉCHEC : un anneau plus central dépend de $anneau"
            echecs=$((echecs + 1))
            break
        fi
        sleep 5
    done
    echo "  $resultat"

    discret client up --detach --wait
done

exit $((echecs > 0))
