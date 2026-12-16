#!/usr/bin/env bash
# Creates an encrypted pg_dump -Fc backup on DB-01, pulls it off-EC2 via R1, and verifies SHA-256.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: backup-db.sh --r1-host <user@ip> --r1-key <path> --known-hosts <path> --pass-file <path> [options]
  --db-host <user@ip>   Database SSH target reachable from R1 (default: ubuntu@10.77.30.10)
  --db-name <name>      Source PostgreSQL database name (default: catalog_stg)
  --out-dir <dir>       Local output directory outside Git (default: local/stage08)
EOF
}

R1_HOST="${R1_HOST:-}"
R1_KEY="${R1_KEY:-}"
KNOWN_HOSTS="${KNOWN_HOSTS:-}"
PASS_FILE="${PASS_FILE:-}"
DB_HOST="${DB_HOST:-ubuntu@10.77.30.10}"
DB_NAME="${DB_NAME:-catalog_stg}"
OUT_DIR="${OUT_DIR:-local/stage08}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --r1-host) R1_HOST="$2"; shift 2 ;;
    --r1-key) R1_KEY="$2"; shift 2 ;;
    --known-hosts) KNOWN_HOSTS="$2"; shift 2 ;;
    --pass-file) PASS_FILE="$2"; shift 2 ;;
    --db-host) DB_HOST="$2"; shift 2 ;;
    --db-name) DB_NAME="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

if [ -z "$R1_HOST" ] || [ -z "$R1_KEY" ] || [ -z "$KNOWN_HOSTS" ] || [ -z "$PASS_FILE" ]; then
  usage
  exit 2
fi

if [ ! -f "$PASS_FILE" ]; then
  echo "Passphrase file not found: $PASS_FILE" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
TMPKEY=$(mktemp /tmp/ops_bkp_key.XXXXXX)
trap 'rm -f "$TMPKEY"' EXIT
cp "$R1_KEY" "$TMPKEY"
chmod 600 "$TMPKEY"

SSH_R1=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$KNOWN_HOSTS" -i "$TMPKEY")
PASS_B64=$(base64 -w0 "$PASS_FILE")
STAMP=$(date -u +"%Y%m%dT%H%M%SZ")
ARCHIVE_NAME="${DB_NAME}-${STAMP}.dump.enc"

META=$(ssh "${SSH_R1[@]}" "$R1_HOST" bash -s -- "$DB_HOST" "$DB_NAME" "$ARCHIVE_NAME" "$PASS_B64" <<'EOF'
set -euo pipefail
DB_HOST="$1"
DB_NAME="$2"
ARCHIVE_NAME="$3"
PASS_B64="$4"
GSSH=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/home/ubuntu/.ssh/lab2-guest-known_hosts -i ~/.ssh/lab2-guest-ed25519)
OUT=$(ssh "${GSSH[@]}" "$DB_HOST" bash -s -- "$DB_NAME" "$ARCHIVE_NAME" "$PASS_B64" <<'INNER'
set -euo pipefail
DB_NAME="$1"
ARCHIVE_NAME="$2"
PASS_B64="$3"
umask 077
trap 'rm -f /tmp/ops_dump.raw /tmp/ops_bkp.pass' EXIT
echo "$PASS_B64" | base64 -d > /tmp/ops_bkp.pass
SRC_COUNT=$(sudo -n runuser -u postgres -- psql -d "$DB_NAME" -Atc "SELECT count(*) FROM products;")
SRC_SKU=$(sudo -n runuser -u postgres -- psql -d "$DB_NAME" -Atc "SELECT sku || ':' || name FROM products WHERE sku='SKU-001';")
SRC_HASH=$(sudo -n runuser -u postgres -- psql -d "$DB_NAME" -Atc "SELECT sku || '|' || name FROM products ORDER BY sku;" | sha256sum | awk '{print $1}')
BKP_UTC=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
sudo -n runuser -u postgres -- pg_dump -Fc "$DB_NAME" > /tmp/ops_dump.raw
openssl enc -aes-256-cbc -pbkdf2 -iter 100000 -salt -in /tmp/ops_dump.raw -out "/tmp/${ARCHIVE_NAME}" -pass file:/tmp/ops_bkp.pass
ENC_SHA=$(sha256sum "/tmp/${ARCHIVE_NAME}" | awk '{print $1}')
ENC_BYTES=$(wc -c < "/tmp/${ARCHIVE_NAME}")
printf "SRC_COUNT=%q\nSRC_SKU=%q\nSRC_HASH=%q\nBKP_UTC=%q\nENC_SHA=%q\nENC_BYTES=%q\n" "$SRC_COUNT" "$SRC_SKU" "$SRC_HASH" "$BKP_UTC" "$ENC_SHA" "$ENC_BYTES"
INNER
)
scp -q "${GSSH[@]}" "${DB_HOST}:/tmp/${ARCHIVE_NAME}" "/tmp/${ARCHIVE_NAME}"
ssh -n "${GSSH[@]}" "$DB_HOST" "rm -f '/tmp/${ARCHIVE_NAME}'"
printf "%s\n" "$OUT"
EOF
)

eval "$META"
LOCAL_ENC="${OUT_DIR}/${ARCHIVE_NAME}"
scp -q "${SSH_R1[@]}" "${R1_HOST}:/tmp/${ARCHIVE_NAME}" "$LOCAL_ENC"
ssh -n "${SSH_R1[@]}" "$R1_HOST" "rm -f '/tmp/${ARCHIVE_NAME}'"

LOCAL_SHA=$(sha256sum "$LOCAL_ENC" | awk '{print $1}')
if [ "$LOCAL_SHA" != "$ENC_SHA" ]; then
  echo "Checksum mismatch! DB01=$ENC_SHA local=$LOCAL_SHA" >&2
  exit 1
fi
printf "%s  %s\n" "$LOCAL_SHA" "$ARCHIVE_NAME" > "${LOCAL_ENC}.sha256"

echo "Backup UTC  : $BKP_UTC"
echo "Archive     : $LOCAL_ENC (${ENC_BYTES} bytes)"
echo "SHA-256     : $LOCAL_SHA"
echo "Source state: rows=$SRC_COUNT | sku=$SRC_SKU | hash=$SRC_HASH"
