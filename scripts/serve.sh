#!/bin/bash
# Démarre le service web local. Ajoutez --lan pour l'ouvrir sur le réseau, avec un jeton.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PYTHON="${HOME}/Library/Application Support/RAIW/venv/bin/python"

if [[ ! -x "${PYTHON}" ]]; then
  echo "Le moteur n'est pas installé. Lancez d'abord scripts/bootstrap-engine.sh ou l'application." >&2
  exit 1
fi

exec "${PYTHON}" "${ROOT}/web/server.py" "$@"
