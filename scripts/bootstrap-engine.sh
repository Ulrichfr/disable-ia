#!/bin/bash
# Installe le moteur remove-ai-watermarks dans Application Support.
# Le même emplacement est utilisé par l'application RAIW.
set -euo pipefail

ROOT="${HOME}/Library/Application Support/RAIW"
ENGINE="${ROOT}/engine"
VENV="${ROOT}/venv"
URL="https://github.com/wiltodelta/remove-ai-watermarks.git"
EXTRAS="visible,heif,lama,migan"

mkdir -p "${ROOT}"

UV="${HOME}/.local/bin/uv"
if [[ ! -x "${UV}" ]]; then
  if [[ -x /opt/homebrew/bin/uv ]]; then
    UV="/opt/homebrew/bin/uv"
  else
    echo "Installation de uv…"
    curl -LsSf https://astral.sh/uv/install.sh | env INSTALLER_NO_MODIFY_PATH=1 sh
    UV="${HOME}/.local/bin/uv"
  fi
fi

echo "Python 3.12…"
"${UV}" python install 3.12

if [[ ! -d "${ENGINE}/.git" ]]; then
  echo "Clone du dépôt…"
  rm -rf "${ENGINE}"
  git clone --filter=blob:none --depth 1 --sparse "${URL}" "${ENGINE}"
  git -C "${ENGINE}" sparse-checkout set --skip-checks src pyproject.toml README.md LICENSE
fi

if [[ ! -x "${VENV}/bin/python" ]]; then
  echo "Environnement Python…"
  rm -rf "${VENV}"
  "${UV}" venv "${VENV}" --python 3.12
fi

echo "Bibliothèques (${EXTRAS})…"
(
  cd "${ENGINE}"
  "${UV}" pip install --python "${VENV}/bin/python" -e ".[${EXTRAS}]"
)

echo "Version :"
"${VENV}/bin/remove-ai-watermarks" --version
git -C "${ENGINE}" rev-parse --short=8 HEAD
git -C "${ENGINE}" log -1 --format=%s
