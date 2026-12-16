#!/usr/bin/env bash
# Emergency incident containment for a K3s namespace:
# captures diagnostics, scales compromised deployment to 0, and optionally redeploys cleanly from pinned digest.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: contain-incident.sh --namespace <staging|prod> --r1-host <user@ip> --r1-key <path> --known-hosts <path> [options]
  --k3s-host <user@ip>   K3s SSH target via R1 (default: ubuntu@10.77.20.10)
  --deploy <name>        Deployment name (default: catalog)
  --redeploy             Re-apply clean Kustomize overlay after quarantine (default: 0)
  --dry-run              Print planned actions without changing cluster state
EOF
}

NS=""
R1_HOST="${R1_HOST:-}"
R1_KEY="${R1_KEY:-}"
KNOWN_HOSTS="${KNOWN_HOSTS:-}"
K3S_HOST="${K3S_HOST:-ubuntu@10.77.20.10}"
DEPLOY_NAME="catalog"
REDEPLOY=0
DRY_RUN=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --namespace) NS="$2"; shift 2 ;;
    --r1-host) R1_HOST="$2"; shift 2 ;;
    --r1-key) R1_KEY="$2"; shift 2 ;;
    --known-hosts) KNOWN_HOSTS="$2"; shift 2 ;;
    --k3s-host) K3S_HOST="$2"; shift 2 ;;
    --deploy) DEPLOY_NAME="$2"; shift 2 ;;
    --redeploy) REDEPLOY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

if [ "$NS" != "staging" ] && [ "$NS" != "prod" ]; then
  echo "--namespace must be staging or prod" >&2
  exit 2
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "[DRY-RUN] UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ) target=$K3S_HOST ns=$NS deploy=$DEPLOY_NAME redeploy=$REDEPLOY"
  echo "[DRY-RUN] Would capture pods/events/logs, scale deployment/$DEPLOY_NAME to 0, and redeploy=$REDEPLOY"
  exit 0
fi

if [ -z "$R1_HOST" ] || [ -z "$R1_KEY" ] || [ -z "$KNOWN_HOSTS" ]; then
  usage
  exit 2
fi

TMPKEY=$(mktemp /tmp/ops_inc_key.XXXXXX)
trap 'rm -f "$TMPKEY"' EXIT
cp "$R1_KEY" "$TMPKEY"
chmod 600 "$TMPKEY"
SSH_R1=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$KNOWN_HOSTS" -i "$TMPKEY")

echo "=== Incident Containment ($NS/$DEPLOY_NAME) at $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="
ssh "${SSH_R1[@]}" "$R1_HOST" bash -s -- "$K3S_HOST" "$NS" "$DEPLOY_NAME" "$REDEPLOY" <<'EOF'
set -euo pipefail
K3S_HOST="$1"
NS="$2"
DEPLOY_NAME="$3"
REDEPLOY="$4"
GSSH=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/home/ubuntu/.ssh/lab2-guest-known_hosts -i ~/.ssh/lab2-guest-ed25519)
ssh "${GSSH[@]}" "$K3S_HOST" bash -s -- "$NS" "$DEPLOY_NAME" "$REDEPLOY" <<'INNER'
set -euo pipefail
NS="$1"
DEPLOY_NAME="$2"
REDEPLOY="$3"
echo "--- Snapshot before quarantine ---"
sudo -n k3s kubectl -n "$NS" get pods -o wide
sudo -n k3s kubectl -n "$NS" get events --sort-by=.lastTimestamp | tail -n 8
sudo -n k3s kubectl -n "$NS" logs "deployment/$DEPLOY_NAME" --tail=10 || true

echo "--- Quarantine: scaling $NS/$DEPLOY_NAME to 0 ---"
sudo -n k3s kubectl -n "$NS" scale "deployment/$DEPLOY_NAME" --replicas=0
sudo -n k3s kubectl -n "$NS" rollout status "deployment/$DEPLOY_NAME" --timeout=60s

if [ "$REDEPLOY" -eq 1 ]; then
  echo "--- Clean redeploy from pinned overlay /home/ubuntu/deploy/overlays/$NS ---"
  sudo -n k3s kubectl apply -k "/home/ubuntu/deploy/overlays/$NS"
  sudo -n k3s kubectl -n "$NS" rollout status "deployment/$DEPLOY_NAME" --timeout=120s
  sudo -n k3s kubectl -n "$NS" get pods -o custom-columns=NAME:.metadata.name,READY:.status.containerStatuses[0].ready,IMAGEID:.status.containerStatuses[0].imageID
fi
INNER
EOF
