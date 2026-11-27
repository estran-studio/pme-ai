# Odoo Community et les modules OCA dont la pile a besoin, chacun tiré d'un
# commit épinglé. Pour en ajouter un : une ligne ADD/RUN de plus, et son nom dans
# ODOO_MODULES du client (ou dans init.sh s'il est structurel).
FROM odoo:19.0-20261112

USER root

# /mnt/extra-addons est un volume de l'image de base : ce qu'on y copierait ici
# serait perdu. Les modules OCA vont dans /opt/oca (voir addons_path).
RUN mkdir -p /opt/oca

# auth_oidc : connexion OpenID Connect (code d'autorisation), que l'auth_oauth
# d'Odoo ne sait pas faire. Dépend de python-jose.
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3-jose \
    && rm -rf /var/lib/apt/lists/*
ADD https://github.com/OCA/server-auth/archive/ae098695c12b50a2be99a8acde107705491d016a.tar.gz /tmp/server-auth.tar.gz
RUN tar -xzf /tmp/server-auth.tar.gz -C /opt/oca --strip-components=1 \
        server-auth-ae098695c12b50a2be99a8acde107705491d016a/auth_oidc \
    && rm /tmp/server-auth.tar.gz

# Modules propres à la pile (addons/), dans un dossier à eux.
COPY addons /opt/pme

USER odoo
