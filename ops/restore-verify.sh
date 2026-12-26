#!/usr/bin/env bash
# Restores an encrypted pg_dump -Fc archive into an isolated PostgreSQL database (never overwriting active DBs)
# and verifies row count, SKU-001, and ordered query SHA-256 against the source database.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: restore-verify.sh --archive <path> --r1-host <user@ip> --r1-key <path> --known-hosts <path> --pass-file <path> [options]
  --db-host <user@ip>     Database SSH target reachable from R1 (default: ubuntu@10.77.30.10)
  --source-db <name>      Source DB for parity comparison (default: catalog_stg)
  --target-db <name>      Isolated restore DB name (default: catalog_restore)
  --expected-hash <sha>   Compare restored ordered query hash against known-good backup hash
  --expected-rows <num>   Compare restored row count against known-good backup metadata
  --hash-sep <char>       Column separator used for query hash (default: |)
EOF
}

ARCHIVE=""
R1_HOST="${R1_HOST:-}"
R1_KEY="${R1_KEY:-}"
KNOWN_HOSTS="${KNOWN_HOSTS:-}"
PASS_FILE="${PASS_FILE:-}"
DB_HOST="${DB_HOST:-ubuntu@10.77.30.10}"
SOURCE_DB="${SOURCE_DB:-catalog_stg}"
TARGET_DB="${TARGET_DB:-catalog_restore}"
EXPECTED_HASH="${EXPECTED_HASH:-}"
EXPECTED_ROWS="${EXPECTED_ROWS:-}"
HASH_SEP="${HASH_SEP:-|}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --archive) ARCHIVE="$2"; shift 2 ;;
    --r1-host) R1_HOST="$2"; shift 2 ;;
    --r1-key) R1_KEY="$2"; shift 2 ;;
    --known-hosts) KNOWN_HOSTS="$2"; shift 2 ;;
    --pass-file) PASS_FILE="$2"; shift 2 ;;
    --db-host) DB_HOST="$2"; shift 2 ;;
    --source-db) SOURCE_DB="$2"; shift 2 ;;
    --target-db) TARGET_DB="$2"; shift 2 ;;
    --expected-hash) EXPECTED_HASH="$2"; shift 2 ;;
    --expected-rows) EXPECTED_ROWS="$2"; shift 2 ;;
    --hash-sep) HASH_SEP="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

if [ -z "$ARCHIVE" ] || [ -z "$R1_HOST" ] || [ -z "$R1_KEY" ] || [ -z "$KNOWN_HOSTS" ] || [ -z "$PASS_FILE" ]; then
  usage
  exit 2
fi

if [ "$TARGET_DB" = "catalog_stg" ] || [ "$TARGET_DB" = "catalog_prod" ] || [ "$TARGET_DB" = "$SOURCE_DB" ]; then
  echo "Refusing to restore directly into active/source DB: $TARGET_DB" >&2
  exit 1
fi

if [ ! -f "$ARCHIVE" ] || [ ! -f "$PASS_FILE" ]; then
  echo "Archive or passphrase file missing" >&2
  exit 1
fi

TMPKEY=$(mktemp /tmp/ops_rst_key.XXXXXX)
trap 'rm -f "$TMPKEY"' EXIT
cp "$R1_KEY" "$TMPKEY"
chmod 600 "$TMPKEY"

SSH_R1=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$KNOWN_HOSTS" -i "$TMPKEY")
LOCAL_SHA=$(sha256sum "$ARCHIVE" | awk '{print $1}')
if [ -f "${ARCHIVE}.sha256" ]; then
  EXP_SHA=$(awk '{print $1}' "${ARCHIVE}.sha256")
  if [ "$LOCAL_SHA" != "$EXP_SHA" ]; then
    echo "Local sha256 file mismatch ($LOCAL_SHA != $EXP_SHA)" >&2
    exit 1
  fi
fi

PASS_B64=$(base64 -w0 "$PASS_FILE")
START_EPOCH=$(date +%s)
REMOTE_ARC="/tmp/ops_restore_$(basename "$ARCHIVE")"

scp -q "${SSH_R1[@]}" "$ARCHIVE" "${R1_HOST}:${REMOTE_ARC}"
RES=$(ssh "${SSH_R1[@]}" "$R1_HOST" bash -s -- "$DB_HOST" "$REMOTE_ARC" "$PASS_B64" "$LOCAL_SHA" "$SOURCE_DB" "$TARGET_DB" "$HASH_SEP" <<'EOF'
set -euo pipefail
DB_HOST="$1"
REMOTE_ARC="$2"
PASS_B64="$3"
LOCAL_SHA="$4"
SOURCE_DB="$5"
TARGET_DB="$6"
HASH_SEP="$7"
GSSH=(-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/home/ubuntu/.ssh/lab2-guest-known_hosts -i ~/.ssh/lab2-guest-ed25519)
scp -q "${GSSH[@]}" "$REMOTE_ARC" "${DB_HOST}:${REMOTE_ARC}"
rm -f "$REMOTE_ARC"

ssh "${GSSH[@]}" "$DB_HOST" bash -s -- "$REMOTE_ARC" "$PASS_B64" "$LOCAL_SHA" "$SOURCE_DB" "$TARGET_DB" "$HASH_SEP" <<'INNER'
set -euo pipefail
REMOTE_ARC="$1"
PASS_B64="$2"
LOCAL_SHA="$3"
SOURCE_DB="$4"
TARGET_DB="$5"
HASH_SEP="$6"
umask 077
trap 'rm -f "$REMOTE_ARC" /tmp/ops_rst.dump /tmp/ops_rst.pass' EXIT
echo "$PASS_B64" | base64 -d > /tmp/ops_rst.pass
RX_SHA=$(sha256sum "$REMOTE_ARC" | awk '{print $1}')
test "$RX_SHA" = "$LOCAL_SHA"
openssl enc -d -aes-256-cbc -pbkdf2 -iter 100000 -in "$REMOTE_ARC" -out /tmp/ops_rst.dump -pass file:/tmp/ops_rst.pass
sudo -n runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='$TARGET_DB' AND pid <> pg_backend_pid();" >/dev/null
sudo -n runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS $TARGET_DB;" >/dev/null 2>&1
sudo -n runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "CREATE DATABASE $TARGET_DB OWNER migrator_stg;" >/dev/null
sudo -n runuser -u postgres -- pg_restore --exit-on-error --dbname="$TARGET_DB" < /tmp/ops_rst.dump

SRC_COUNT=$(sudo -n runuser -u postgres -- psql -d "$SOURCE_DB" -Atc "SELECT count(*) FROM products;")
SRC_SKU=$(sudo -n runuser -u postgres -- psql -d "$SOURCE_DB" -Atc "SELECT sku || ':' || name FROM products WHERE sku='SKU-001';")
SRC_HASH=$(sudo -n runuser -u postgres -- psql -d "$SOURCE_DB" -Atc "SELECT sku || '$HASH_SEP' || name FROM products ORDER BY sku;" | sha256sum | awk '{print $1}')

RST_COUNT=$(sudo -n runuser -u postgres -- psql -d "$TARGET_DB" -Atc "SELECT count(*) FROM products;")
RST_SKU=$(sudo -n runuser -u postgres -- psql -d "$TARGET_DB" -Atc "SELECT sku || ':' || name FROM products WHERE sku='SKU-001';")
RST_HASH=$(sudo -n runuser -u postgres -- psql -d "$TARGET_DB" -Atc "SELECT sku || '$HASH_SEP' || name FROM products ORDER BY sku;" | sha256sum | awk '{print $1}')

printf "RX_SHA=%q\nSRC_COUNT=%q\nSRC_SKU=%q\nSRC_HASH=%q\nRST_COUNT=%q\nRST_SKU=%q\nRST_HASH=%q\n" "$RX_SHA" "$SRC_COUNT" "$SRC_SKU" "$SRC_HASH" "$RST_COUNT" "$RST_SKU" "$RST_HASH"
INNER
EOF
)

eval "$RES"
END_EPOCH=$(date +%s)
DUR=$((END_EPOCH - START_EPOCH))

echo "Target DB : $TARGET_DB | Duration: ${DUR}s | SHA-256: $RX_SHA"
echo "Source    : rows=$SRC_COUNT | sku=$SRC_SKU | hash=${SRC_HASH:0:16}..."
echo "Restored  : rows=$RST_COUNT | sku=$RST_SKU | hash=${RST_HASH:0:16}..."

if [ -n "$EXPECTED_HASH" ]; then
  if [ -n "$EXPECTED_ROWS" ]; then
    test "$RST_COUNT" = "$EXPECTED_ROWS"
  fi
  test "$RST_HASH" = "$EXPECTED_HASH"
  echo "Parity    : EXACT MATCH (against --expected-hash)"
else
  test "$SRC_COUNT" = "$RST_COUNT"
  test "$SRC_SKU" = "$RST_SKU"
  test "$SRC_HASH" = "$RST_HASH"
  echo "Parity    : EXACT MATCH"
fi
