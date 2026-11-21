#!/bin/sh
# Crée ou met à jour un rôle PostgreSQL et, au besoin, sa base. Idempotent :
# chaque anneau l'exécute à chaque démarrage pour provisionner ses propres accès,
# si bien que l'anneau 0 n'a pas à connaître ceux qui dépendent de lui.
#
# Connexion superutilisateur : PGHOST, PGUSER, PGPASSWORD.
# ROLE, ROLE_PASSWORD   rôle à créer ; son mot de passe est resynchronisé.
# ROLE_BASE             base à créer, propriété du rôle (optionnel).
# ROLE_CREATEDB=1       le rôle crée lui-même ses bases (optionnel).
set -eu

attribut=NOCREATEDB
[ "${ROLE_CREATEDB:-}" = 1 ] && attribut=CREATEDB

psql --dbname postgres --quiet --set ON_ERROR_STOP=1 \
    --set role="$ROLE" --set mdp="$ROLE_PASSWORD" \
    --set attribut="$attribut" --set base="${ROLE_BASE:-}" <<'SQL'
SELECT format('CREATE ROLE %I', :'role')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'role') \gexec

SELECT format('ALTER ROLE %I LOGIN %s PASSWORD %L', :'role', :'attribut', :'mdp') \gexec

SELECT format('CREATE DATABASE %I OWNER %I', :'base', :'role')
WHERE :'base' <> ''
  AND NOT EXISTS (SELECT FROM pg_database WHERE datname = :'base') \gexec
SQL
