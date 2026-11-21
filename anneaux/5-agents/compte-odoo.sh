#!/bin/sh
# Démarre en root le temps de donner le volume des clés à l'utilisateur odoo.
set -eu
chown odoo: /run/agent
exec runuser --user odoo -- odoo shell --no-http </compte-odoo.py
