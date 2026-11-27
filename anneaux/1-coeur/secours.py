# Exécuté par `odoo shell` (qui fournit `env`) à chaque démarrage : la connexion
# de secours (courriel ADMIN_COURRIEL et ODOO_ADMIN_PASSWORD, si Authentik est en
# panne) demande aussi un code TOTP, dont le secret est ODOO_ADMIN_TOTP. Sans
# lui, ce formulaire contournerait le second facteur exigé par Authentik.
# La connexion par Authentik ne redemande pas ce code (voir pme_sso).
import base64
import os

secret = base64.b32encode(bytes.fromhex(os.environ["ODOO_ADMIN_TOTP"])).decode()
admin = env["res.users"].search([("login", "=", os.environ["ADMIN_COURRIEL"])])
admin.ensure_one()
if admin.sudo().totp_secret != secret:
    admin.sudo().totp_secret = secret

env.cr.commit()
