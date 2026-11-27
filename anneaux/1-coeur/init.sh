#!/bin/bash
# Crée la base Odoo au premier démarrage, installe les modules de ODOO_MODULES
# qui ne le sont pas encore, pose le nom et le logo de l'entreprise, branche la
# connexion sur Authentik et protège la connexion de secours. Idempotent.
set -euo pipefail

if ! psql --dbname odoo --command 'SELECT 1 FROM ir_module_module LIMIT 1' >/dev/null 2>&1; then
    # Le pays fixe le plan comptable : il doit être posé avant d'installer `account`.
    odoo db init odoo \
        --language "$ODOO_LANGUE" --country "$ODOO_PAYS" \
        --username "$ADMIN_COURRIEL" --password "$ODOO_ADMIN_PASSWORD"
fi

# Modules de la pile, quel que soit le choix du client : pme_sso (et auth_oidc,
# dont il dépend) pour sso.py, auth_totp pour secours.py.
manquants=$(psql --dbname odoo --tuples-only --no-align --set modules="$ODOO_MODULES pme_sso auth_totp" <<'SQL'
SELECT m FROM unnest(string_to_array(:'modules', ' ')) AS m
WHERE NOT EXISTS (SELECT FROM ir_module_module WHERE name = m AND state = 'installed')
SQL
)

if [ -n "$manquants" ]; then
    # shellcheck disable=SC2086  # un argument par module
    odoo module install --database odoo $manquants
fi

odoo shell --no-http </sso.py
odoo shell --no-http </marque.py
odoo shell --no-http </secours.py
