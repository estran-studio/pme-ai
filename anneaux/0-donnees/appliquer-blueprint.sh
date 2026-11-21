#!/bin/sh
# Applique un blueprint Authentik (chemin relatif à /blueprints). Idempotent.
#
# Au premier démarrage, les flux et mappings par défaut qu'un blueprint
# référence sont créés par le worker après que le serveur s'est déclaré sain :
# on réessaie jusqu'à ce qu'ils existent, cinq minutes au plus.
set -eu

essais=60
until ak apply_blueprint "$1" >/tmp/sortie 2>&1; do
    essais=$((essais - 1))
    if [ "$essais" -eq 0 ]; then
        grep -v '"level": "info"' /tmp/sortie >&2
        exit 1
    fi
    sleep 5
done
