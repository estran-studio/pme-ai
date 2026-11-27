from odoo import api, models
from odoo.tools import escape_psql


class ResUsers(models.Model):
    _inherit = "res.users"

    @api.model
    def _auth_oauth_signin(self, provider, validation, params):
        """Relie à la première connexion l'utilisateur interne dont l'identifiant
        est le courriel du compte Authentik.

        Le lien porte ensuite sur l'identifiant Authentik (`sub`), qui ne change
        pas : modifier un courriel dans Authentik ne fait pas entrer dans le
        compte Odoo d'un autre une fois celui-ci relié. Un compte Authentik sans
        utilisateur Odoo est refusé, au lieu d'être inscrit comme utilisateur
        portail : il faut l'ajouter dans Odoo avec le même courriel.
        """
        sub = validation["user_id"]
        courriel = (validation.get("email") or "").strip()
        relie = self.search_count([("oauth_provider_id", "=", provider), ("oauth_uid", "=", sub)])
        if not relie and courriel:
            utilisateur = self.search([
                ("login", "=ilike", escape_psql(courriel)),
                ("share", "=", False),
                ("oauth_uid", "=", False),
            ])
            if len(utilisateur) == 1:
                utilisateur.write({"oauth_provider_id": provider, "oauth_uid": sub})
        return super(ResUsers, self.with_context(no_user_creation=True))._auth_oauth_signin(
            provider, validation, params
        )

    def _check_credentials(self, credential, env):
        """Pas de second facteur d'Odoo après Authentik, qui l'exige déjà. Il
        reste demandé pour la connexion par mot de passe."""
        resultat = super()._check_credentials(credential, env)
        if resultat.get("auth_method") == "oauth":
            resultat["mfa"] = "skip"
        return resultat
