#!/bin/bash
# Installe le moteur s'il manque, puis ouvre le service web local.
set -euo pipefail
cd "$(dirname "$0")"
chmod +x scripts/bootstrap-engine.sh scripts/serve.sh
./scripts/bootstrap-engine.sh
./scripts/serve.sh &
server=$!
ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if curl -sf "http://127.0.0.1:8765/api/health" >/dev/null; then
    ready=1
    break
  fi
  sleep 0.4
done
if [[ "${ready}" -eq 1 ]]; then
  open "http://127.0.0.1:8765/"
else
  echo "Le service n'a pas répondu. Le journal suit dans cette fenêtre."
fi
wait "${server}"
