#!/usr/bin/env bash
#
# Builds the kubera-updater image on the homelab docker host and installs the
# systemd timer that runs it daily.
#
#   ./deploy/deploy.sh              build + install, seed the host .env if it has none
#   ./deploy/deploy.sh --push-env   also overwrite the host .env from the local one
#   ./deploy/deploy.sh --run        also run the updater once right away
#
# The ssh target comes from DEPLOY_HOST, set in the environment or in the local .env.
# The image this one replaces stays on the host as kubera-updater:previous; to go back:
#   docker tag kubera-updater:previous kubera-updater:latest

set -euo pipefail

REMOTE_DIR=/opt/kubera-updater
IMAGE=kubera-updater:latest

push_env=false
run_now=false
for arg in "$@"; do
  case "$arg" in
    --push-env) push_env=true ;;
    --run) run_now=true ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

cd "$(dirname "$0")/.."

HOST="${DEPLOY_HOST:-$(sed -nE 's/^DEPLOY_HOST=//p' .env 2>/dev/null | tail -1)}"
if [[ -z "$HOST" ]]; then
  echo "Set DEPLOY_HOST (environment or .env) to the ssh target, e.g. root@docker-host." >&2
  exit 1
fi

ssh "$HOST" "mkdir -p $REMOTE_DIR"

if ! ssh "$HOST" "test -s $REMOTE_DIR/.env"; then
  push_env=true
fi

if $push_env; then
  if [[ ! -f .env ]]; then
    echo "No local .env to copy. Create $REMOTE_DIR/.env on $HOST (see .env.example)." >&2
    exit 1
  fi
  if grep -qE "^[A-Z_]+=[\"']" .env; then
    echo "Quoted values in .env: docker --env-file would keep the quotes. Remove them." >&2
    exit 1
  fi
  # Only the variables the worker knows about leave this machine.
  keys=$(sed -nE 's/^([A-Z_]+)=.*/\1/p' .env.example | paste -sd'|' -)
  echo "Copying .env to $HOST:$REMOTE_DIR/.env"
  grep -E "^($keys)=" .env | grep -v '^DEPLOY_HOST=' | ssh "$HOST" "umask 077 && cat > $REMOTE_DIR/.env"
fi

echo "Building $IMAGE on $HOST"
ssh "$HOST" "if docker image inspect $IMAGE >/dev/null 2>&1; then docker tag $IMAGE ${IMAGE%:*}:previous; fi"
COPYFILE_DISABLE=1 tar --format=ustar -cf - Dockerfile .dockerignore package.blood package.lock src \
  | ssh "$HOST" "DOCKER_BUILDKIT=1 docker build -t $IMAGE -"

echo "Installing systemd units"
scp -q deploy/kubera-updater.service deploy/kubera-updater.timer "$HOST:/etc/systemd/system/"
ssh "$HOST" "systemctl daemon-reload && systemctl enable --now kubera-updater.timer \
  && systemctl list-timers kubera-updater.timer --no-pager"

if $run_now; then
  echo "Running the updater once"
  ssh "$HOST" 'since=$(date "+%Y-%m-%d %H:%M:%S"); systemctl start kubera-updater.service; status=$?
    journalctl -u kubera-updater.service --since "$since" --no-pager -o cat; exit $status'
fi
