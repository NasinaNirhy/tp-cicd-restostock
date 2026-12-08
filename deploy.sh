#!/usr/bin/env bash
set -euo pipefail

if [ "${SIMULATE_FAIL:-0}" = "1" ]; then
  echo "Erreur : simulation d'echec du controle HTTP / de demarrage" >&2
  exit 1
fi

IMAGE_REF="${1:-}"
EXPECTED_VERSION="${2:-2.0.0}"
CONTAINER_NAME="restostock"
HOST_PORT="5000"
CONTAINER_PORT="5000"
STATE_FILE="$HOME/.restostock_last_good_digest"
TIMEOUT_SECONDS=60

if [ -z "$IMAGE_REF" ]; then
  echo "Usage: $0 <image@sha256:digest> [expected_version]"
  exit 1
fi

if docker ps -q --filter "name=^/${CONTAINER_NAME}$" | grep -q .; then
  CURRENT_DIGEST=$(docker inspect --format='{{.Image}}' "$CONTAINER_NAME" || true)
  if [ -n "$CURRENT_DIGEST" ]; then
    echo "$CURRENT_DIGEST" > "$STATE_FILE"
    echo "Digest précédent enregistré pour retour arrière : $CURRENT_DIGEST"
  fi
fi

echo "Récupération de l'image par digest : $IMAGE_REF"
docker pull "$IMAGE_REF"

docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
docker run -d \
  --restart unless-stopped \
  --name "$CONTAINER_NAME" \
  -p "${HOST_PORT}:${CONTAINER_PORT}" \
  "$IMAGE_REF"

echo "Vérification de /health puis /version (délai max : ${TIMEOUT_SECONDS}s)..."
ELAPSED=0
HEALTH_BODY=""
VERSION_BODY=""

while [ "$ELAPSED" -lt "$TIMEOUT_SECONDS" ]; do
  if HEALTH_BODY=$(curl -fsS "http://127.0.0.1:${HOST_PORT}/health" 2>/dev/null) && echo "$HEALTH_BODY" | grep -q '"status"[[:space:]]*:[[:space:]]*"healthy"'; then
    if VERSION_BODY=$(curl -fsS "http://127.0.0.1:${HOST_PORT}/version" 2>/dev/null); then
      if [ -z "$EXPECTED_VERSION" ] || echo "$VERSION_BODY" | grep -q "\"version\"[[:space:]]*:[[:space:]]*\"${EXPECTED_VERSION}\""; then
        echo "Succès : /health est healthy et /version correspond (${VERSION_BODY})"
        exit 0
      fi
    fi
  fi
  sleep 2
  ELAPSED=$((ELAPSED + 2))
done

echo "Échec après ${TIMEOUT_SECONDS}s : health='${HEALTH_BODY}' version='${VERSION_BODY}'"
exit 1