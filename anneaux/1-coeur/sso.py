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

# Odoo ne relie pas de lui-même un utilisateur existant à son identité externe,
# et n'en crée pas d'interne à la connexion. Le lien se fait donc ici, par le
# courriel : même adresse dans Authentik et comme identifiant Odoo. Un
# utilisateur ajouté ensuite est relié au prochain démarrage.
for utilisateur in env["res.users"].search([("share", "=", False), ("login", "like", "@")]):
    if utilisateur.oauth_provider_id != authentik or utilisateur.oauth_uid != utilisateur.login:
        utilisateur.write({"oauth_provider_id": authentik.id, "oauth_uid": utilisateur.login})

env.cr.commit()
