#!/command/with-contenv sh
# shellcheck shell=sh
# Exécuté par s6 à chaque démarrage du conteneur Hermes, avant la passerelle
# (monté dans /etc/cont-init.d). Idempotent.
set -eu

# Configuration imposée (« managed scope ») : hermes.yaml, complété par ce qui
# dépend du client. Les valeurs y sont écrites en clair, parce que les profils
# nommés ne voient pas l'environnement du conteneur.
# L'image n'a pas de bibliothèque YAML : les sections générées sont ajoutées
# en JSON, que YAML lit tel quel.
python - <<'PY'
import json
import os

env = os.environ
modele = {"provider": env["MODELES_FOURNISSEUR"], "default": env["MODELE"]}
if env.get("MODELES_URL"):
    modele["base_url"] = env["MODELES_URL"]
if env.get("MODELES_CLE"):
    modele["api_key"] = env["MODELES_CLE"]
# Interface de chat, servie derrière Traefik sur agents.<domaine>.
webapp = {"enabled": True, "host": "0.0.0.0", "port": 9120, "public_url": env["AGENTS_URL"]}

with open("/etc/hermes/config.yaml", "w") as sortie:
    sortie.write(open("/etc/pme/hermes.yaml").read())
    for section, valeur in (("model", modele), ("webapp", webapp)):
        sortie.write(f"{section}: {json.dumps(valeur, ensure_ascii=False)}\n")
PY

# Un profil par rôle de profils/*.md. Le fichier est le SOUL du profil : il est
# réécrit à chaque démarrage, donc il se modifie dans le dépôt, pas dans Hermes.
# Le gabarit passe par l'entrée standard : ouvert ici en root, il n'a pas à être
# lisible par l'utilisateur hermes sur l'hôte.
for gabarit in /etc/pme/profils/*.md; do
    role=$(basename "$gabarit" .md)
    profil=$HERMES_HOME/profiles/$role
    [ -d "$profil" ] || s6-setuidgid hermes hermes profile create "$role" --no-skills --no-alias
    s6-setuidgid hermes python -c '
import os, string, sys
variables = {nom: os.environ[nom] for nom in ("ENTREPRISE_NOM", "ENTREPRISE_DESCRIPTION")}
open(sys.argv[1], "w").write(string.Template(sys.stdin.read()).safe_substitute(variables))
' "$profil/SOUL.md" <"$gabarit"
done
