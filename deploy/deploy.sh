#!/usr/bin/env bash
# Publishes Leer to the server: builds the app here, copies the code, rebuilds and restarts only the `leer` service.
# Your server's address goes in deploy/.env (never committed; see deploy/env.example). The password goes in SSHPASS.
#   SSHPASS=… deploy/deploy.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ ! -f "$ROOT/deploy/.env" ] || . "$ROOT/deploy/.env"
HOST="${LEER_HOST:?Falta LEER_HOST en deploy/.env}"
URL="${LEER_URL:?Falta LEER_URL en deploy/.env}"
COMPOSE_DIR="${LEER_COMPOSE_DIR:-/opt/leer}"
: "${SSHPASS:?Falta la contraseña del servidor en SSHPASS}"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)

echo "› Compilando la app"
# The build runs third-party tools: they do not get to see the server password.
(cd "$ROOT/app" && env -u SSHPASS npm run build >/dev/null)
export SSHPASS

echo "› Copiando el código a $HOST:/opt/leer/src"
sshpass -e ssh "${SSH_OPTS[@]}" "$HOST" 'mkdir -p /opt/leer/src /opt/leer/data/public /opt/leer/data/backups'
sshpass -e rsync -az --delete -e "ssh ${SSH_OPTS[*]}" \
  --exclude .git --exclude .superpowers --exclude node_modules --exclude /server/dist \
  --exclude /app/android --exclude '*.log' --exclude '.env*' \
  "$ROOT/" "$HOST:/opt/leer/src/"

APK="$ROOT/app/leer.apk"
if [ -f "$APK" ]; then
  echo "› Copiando la app de Android"
  sshpass -e rsync -az -e "ssh ${SSH_OPTS[*]}" "$APK" "$HOST:/opt/leer/data/public/leer.apk"
fi

echo "› Reconstruyendo y arrancando el servicio"
# The container runs as user 1000 and needs to write its database, thumbnails and backups.
sshpass -e ssh "${SSH_OPTS[@]}" "$HOST" "chown -R 1000:1000 /opt/leer/data && cd '$COMPOSE_DIR' && docker compose up -d --build leer"

echo "› Comprobando"
for _ in $(seq 1 30); do
  if curl -fsS "$URL/leer/api/health" 2>/dev/null | grep -q '"ok":true'; then echo "Publicado."; exit 0; fi
  sleep 2
done
echo "El servicio no responde en $URL/leer/api/health" >&2
exit 1
