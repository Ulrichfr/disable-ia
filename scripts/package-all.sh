#!/bin/bash
# Construit l'application, puis les archives dans dist/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="${ROOT}/dist"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

if pgrep -x RAIW >/dev/null 2>&1; then
  osascript -e 'tell application "RAIW" to quit' || true
  sleep 1
fi

make -C "${ROOT}" app

python3 - "${STAGE}" "${ROOT}" <<'PY'
import pathlib, sys
stage = pathlib.Path(sys.argv[1])
root = pathlib.Path(sys.argv[2])

def convert(source: pathlib.Path, target: pathlib.Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for path in source.iterdir():
        if not path.is_file():
            continue
        text = path.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        if path.suffix == ".ps1":
            text = b"\xef\xbb\xbf" + text
        (target / path.name).write_bytes(text)

convert(root / "packaging/windows", stage / "win-src")
convert(root / "packaging/windows-nvidia", stage / "nvidia-src")
bat = (root / "packaging/windows/RAIW.bat").read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
(stage / "nvidia-src/RAIW.bat").write_bytes(bat)
PY

MAC="${STAGE}/mac"
mkdir -p "${MAC}"
cp -R "${DIST}/RAIW.app" "${MAC}/RAIW.app"
cp "${ROOT}/packaging/mac-liremoi.txt" "${MAC}/LIREMOI.txt"
ln -s /Applications "${MAC}/Applications"

WEB="${STAGE}/web"
mkdir -p "${WEB}/scripts" "${WEB}/web/static"
cp "${ROOT}/packaging/web-liremoi.txt" "${WEB}/LIREMOI.txt"
cp "${ROOT}/docs/tuto-web.md" "${WEB}/TUTO.md"
cp "${ROOT}/packaging/web/install.command" "${WEB}/install.command"
cp "${ROOT}/scripts/bootstrap-engine.sh" "${ROOT}/scripts/serve.sh" "${WEB}/scripts/"
cp "${ROOT}/web/server.py" "${ROOT}/web/service.py" "${WEB}/web/"
cp "${ROOT}/web/static/"* "${WEB}/web/static/"
chmod +x "${WEB}/install.command" "${WEB}/scripts/"*.sh

WIN="${STAGE}/win"
mkdir -p "${WIN}/web/static"
cp "${STAGE}/win-src/"* "${WIN}/"
cp "${ROOT}/docs/tuto-web.md" "${WIN}/TUTO.md"
cp "${ROOT}/web/server.py" "${ROOT}/web/service.py" "${WIN}/web/"
cp "${ROOT}/web/static/"* "${WIN}/web/static/"

NVIDIA="${STAGE}/nvidia"
mkdir -p "${NVIDIA}/web/static"
cp "${STAGE}/nvidia-src/"* "${NVIDIA}/"
cp "${ROOT}/docs/tuto-web.md" "${NVIDIA}/TUTO.md"
cp "${ROOT}/web/server.py" "${ROOT}/web/service.py" "${NVIDIA}/web/"
cp "${ROOT}/web/static/"* "${NVIDIA}/web/static/"

rm -f "${DIST}/RAIW-mac.zip" "${DIST}/RAIW-mac.dmg" "${DIST}/RAIW-web.zip" "${DIST}/RAIW-windows.zip" "${DIST}/RAIW-windows-nvidia.zip"
ditto -c -k --norsrc "${MAC}" "${DIST}/RAIW-mac.zip"
ditto -c -k --norsrc "${WEB}" "${DIST}/RAIW-web.zip"
ditto -c -k --norsrc "${WIN}" "${DIST}/RAIW-windows.zip"
ditto -c -k --norsrc "${NVIDIA}" "${DIST}/RAIW-windows-nvidia.zip"
hdiutil create -volname "RAIW" -srcfolder "${MAC}" -ov -format UDZO "${DIST}/RAIW-mac.dmg" >/dev/null

echo "Mac     ${DIST}/RAIW-mac.dmg"
echo "Mac zip ${DIST}/RAIW-mac.zip"
echo "Web     ${DIST}/RAIW-web.zip"
echo "Windows ${DIST}/RAIW-windows.zip"
echo "NVIDIA  ${DIST}/RAIW-windows-nvidia.zip"
ls -lh "${DIST}/RAIW-mac.dmg" "${DIST}/RAIW-mac.zip" "${DIST}/RAIW-web.zip" "${DIST}/RAIW-windows.zip" "${DIST}/RAIW-windows-nvidia.zip"
