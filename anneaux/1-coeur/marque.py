# Exécuté par `odoo shell` (qui fournit `env`) à chaque démarrage : pose le nom
# et le logo de l'entreprise sur la société et, si le module website est là, sur
# ses sites. Ils se modifient donc dans clients/<nom>/, pas dans Odoo.
# Sans marque/logo.png, le logo actuel est laissé tel quel.
import base64
import os
import pathlib

valeurs = {"name": os.environ["ENTREPRISE_NOM"]}
logo = pathlib.Path("/etc/pme/marque/logo.png")
if logo.exists():
    valeurs["logo"] = base64.b64encode(logo.read_bytes())

env.ref("base.main_company").write(valeurs)
if "website" in env:
    env["website"].search([]).write(valeurs)

env.cr.commit()
