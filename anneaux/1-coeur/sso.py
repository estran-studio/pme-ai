# Exécuté par `odoo shell` (qui fournit `env`) à chaque démarrage : branche la
# connexion d'Odoo sur Authentik, en OpenID Connect par le module OCA auth_oidc.
# Idempotent.
import os

SSO = os.environ["SSO_URL"]

valeurs = {
    "name": "Authentik",
    "body": "Se connecter avec le compte de l'entreprise",
    "flow": "id_token_code",
    "client_id": "odoo",
    "client_secret": os.environ["ODOO_SSO_SECRET"],
    "auth_endpoint": f"{SSO}/application/o/authorize/",
    "token_endpoint": f"{SSO}/application/o/token/",
    "jwks_uri": f"{SSO}/application/o/odoo/jwks/",
    "validation_endpoint": f"{SSO}/application/o/userinfo/",
    "scope": "openid profile email",
    "enabled": True,
    "sequence": 1,
}
Fournisseurs = env["auth.oauth.provider"]
authentik = Fournisseurs.search([("client_id", "=", "odoo")])
if authentik:
    authentik.write(valeurs)
else:
    authentik = Fournisseurs.create(valeurs)

# Un seul fournisseur d'identité : celui d'Odoo.com est activé d'office.
env.ref("auth_oauth.provider_openerp").enabled = False

# Un utilisateur est relié à son compte Authentik à sa première connexion, par le
# courriel (voir le module pme_sso).

env.cr.commit()
