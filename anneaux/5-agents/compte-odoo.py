# Exécuté par `odoo shell` (qui fournit `env`, en superutilisateur) à chaque
# démarrage de l'anneau. Maintient le compte de service de l'agent dans Odoo et
# dépose sa clé d'API dans le volume lu par odoo-mcp. Idempotent.
#
# Le compte n'a pas de mot de passe : il ne peut s'authentifier que par sa clé,
# et ses droits sont exactement ceux des groupes de AGENT_ODOO_GROUPES.
import os
import pathlib

LOGIN = "agent-ia"
FICHIER_CLE = pathlib.Path("/run/agent/cle-odoo")

groupes = [env.ref(xmlid).id for xmlid in os.environ["AGENT_ODOO_GROUPES"].split(",")]
valeurs = {"name": "Agent IA", "active": True, "group_ids": [(6, 0, groupes)]}

compte = env["res.users"].with_context(active_test=False).search([("login", "=", LOGIN)])
if compte:
    compte.write(valeurs)
else:
    compte = env["res.users"].with_context(no_reset_password=True).create({**valeurs, "login": LOGIN})

Cles = env["res.users.apikeys"]
cle = FICHIER_CLE.read_text() if FICHIER_CLE.exists() else ""
if not cle or Cles._check_credentials(scope="rpc", key=cle) != compte.id:
    Cles.search([("user_id", "=", compte.id)])._remove()
    # sudo() : seule façon d'émettre une clé sans date d'expiration.
    cle = Cles.with_user(compte).sudo()._generate("rpc", "odoo-mcp", None)
    FICHIER_CLE.write_text(cle)
    FICHIER_CLE.chmod(0o444)

env.cr.commit()
