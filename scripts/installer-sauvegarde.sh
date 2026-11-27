#!/usr/bin/env bash
# Planifie, par des minuteries systemd de l'utilisateur, la sauvegarde
# quotidienne de tous les clients et le test de restauration hebdomadaire de
# chacun. Rejouable : les unités sont réécrites avec le chemin du dépôt.
# Requiert que l'utilisateur ait « linger » (loginctl enable-linger), pour que
# ses minuteries tournent sans session ouverte.
set -euo pipefail

heure=${1:-03:30}
racine=$(cd "$(dirname "$0")/.." && pwd)
unites=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
mkdir -p "$unites"

cat >"$unites/pme-sauvegarde.service" <<EOF
[Unit]
Description=Sauvegarde Restic des clients pme-ai

[Service]
Type=oneshot
ExecStart=$racine/scripts/sauvegarder.sh
EOF

cat >"$unites/pme-sauvegarde.timer" <<EOF
[Unit]
Description=Sauvegarde quotidienne des clients pme-ai

[Timer]
OnCalendar=*-*-* $heure:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

cat >"$unites/pme-verification.service" <<EOF
[Unit]
Description=Test de restauration des sauvegardes pme-ai

[Service]
Type=oneshot
ExecStart=$racine/scripts/verifier-sauvegarde.sh
EOF

# Le dimanche à midi, loin de la sauvegarde : la rétention qui la suit et la
# vérification du dépôt prennent chacune un verrou exclusif sur le dépôt.
cat >"$unites/pme-verification.timer" <<EOF
[Unit]
Description=Test de restauration hebdomadaire des sauvegardes pme-ai

[Timer]
OnCalendar=Sun *-*-* 12:00:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now pme-sauvegarde.timer pme-verification.timer
systemctl --user list-timers 'pme-*'
