#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${ROOT}/.build/release/RAIW"
APP="${ROOT}/dist/RAIW.app"
ICONSET="${ROOT}/dist/AppIcon.iconset"

if [[ ! -x "${BIN}" ]]; then
  echo "Binaire absent. Lancez d'abord : swift build -c release" >&2
  exit 1
fi

rm -rf "${APP}" "${ICONSET}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources" "${ICONSET}"
cp "${BIN}" "${APP}/Contents/MacOS/RAIW"
cp "${ROOT}/Resources/Info.plist" "${APP}/Contents/Info.plist"
mkdir -p "${APP}/Contents/Resources/web/static"
cp "${ROOT}/web/server.py" "${ROOT}/web/service.py" "${APP}/Contents/Resources/web/"
cp "${ROOT}/web/static/"* "${APP}/Contents/Resources/web/static/"
chmod +x "${APP}/Contents/MacOS/RAIW"

swiftc "${ROOT}/scripts/make-icon.swift" -o "${ROOT}/dist/make-icon" \
  -framework CoreGraphics -framework ImageIO -framework Foundation
"${ROOT}/dist/make-icon" "${ICONSET}"
iconutil -c icns "${ICONSET}" -o "${APP}/Contents/Resources/AppIcon.icns"
rm -rf "${ICONSET}" "${ROOT}/dist/make-icon"

codesign --force --sign - "${APP}"
rm -rf "${HOME}/Applications/RAIW.app"
mkdir -p "${HOME}/Applications"
cp -R "${APP}" "${HOME}/Applications/RAIW.app"
echo "Application : ${HOME}/Applications/RAIW.app"
