#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

VERSION=${1:?Usage: bash deploy.sh 5.0}
PREFIX=savelev-08
PORT=8024
REGISTRY=localhost:6008
IMAGE=$REGISTRY/$PREFIX/probe:$VERSION
REGISTRY_CONTAINER=$PREFIX-registry

if [[ $(docker info --format '{{.Swarm.LocalNodeState}}') != active ]]; then
  docker swarm init --advertise-addr "${SWARM_ADVERTISE_ADDR:-eth0}"
fi

if ! docker container inspect "$REGISTRY_CONTAINER" >/dev/null 2>&1; then
  docker run -d --restart unless-stopped --name "$REGISTRY_CONTAINER" \
    -p 127.0.0.1:6008:5000 \
    -v "$PREFIX-registry:/var/lib/registry" registry:2
elif [[ $(docker inspect -f '{{.State.Running}}' "$REGISTRY_CONTAINER") != true ]]; then
  docker start "$REGISTRY_CONTAINER"
fi

SECONDS=0
until curl -fs --max-time 2 "http://$REGISTRY/v2/" >/dev/null; do
  if (( SECONDS >= 45 )); then
    echo "Registry did not become ready on $REGISTRY." >&2
    exit 1
  fi
  sleep 1
done

BUILDKIT_PROGRESS=plain docker build --build-arg "VERSION=$VERSION" -t "$IMAGE" .
docker push "$IMAGE"
VERSION="$VERSION" docker stack deploy --detach=false -c stack.yaml "$PREFIX"

SECONDS=0
until curl -fs --max-time 2 "http://127.0.0.1:$PORT/notes"; do
  if (( SECONDS >= 90 )); then
    echo "Application did not become ready on port $PORT." >&2
    exit 1
  fi
  sleep 2
done
