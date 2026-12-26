#!/usr/bin/env bash
# Controlled Site-2 (R2) failover promotion script for lab2-db-standby + standby edge.
set -euo pipefail

DB_CONTAINER="${DB_CONTAINER:-lab2-db-standby}"
EDGE_IP="${EDGE_IP:-100.71.126.56}"
EDGE_PORT="${EDGE_PORT:-19443}"
CA_CERT="${CA_CERT:-/etc/lab2-ha/certs/lab-ca.crt}"
EXPECTED_NAME="${EXPECTED_NAME:-Kopi Reguler}"
DRY_RUN="${DRY_RUN:-0}"

if [ "$DRY_RUN" = "1" ]; then
  echo "DRY_RUN: would verify recovery state, promote ${DB_CONTAINER}, and probe https://prod.lab.test:${EDGE_PORT}/products/SKU-001"
  exit 0
fi

T0=$(date +%s)
IN_REC=$(docker exec "$DB_CONTAINER" su - postgres -c "psql -Atc 'SELECT pg_is_in_recovery();'")
echo "Initial pg_is_in_recovery=${IN_REC}"

if [ "$IN_REC" = "t" ]; then
  docker exec "$DB_CONTAINER" su - postgres -c "psql -Atc 'SELECT pg_promote(true, 30);'"
  for i in $(seq 1 30); do
    NOW_REC=$(docker exec "$DB_CONTAINER" su - postgres -c "psql -Atc 'SELECT pg_is_in_recovery();'" 2>/dev/null || echo "t")
    if [ "$NOW_REC" = "f" ]; then
      echo "PROMOTED in attempt ${i} (pg_is_in_recovery=f)"
      break
    fi
    sleep 1
  done
fi

PASS_COUNT=0
for i in $(seq 1 10); do
  BODY=$(curl -fsS --max-time 4 --cacert "$CA_CERT" --resolve "prod.lab.test:${EDGE_PORT}:${EDGE_IP}" "https://prod.lab.test:${EDGE_PORT}/products/SKU-001" 2>/dev/null || true)
  if echo "$BODY" | grep -q "$EXPECTED_NAME"; then
    PASS_COUNT=$((PASS_COUNT + 1))
    echo "Probe #${i}: HTTP 200 OK | ${BODY}"
    if [ "$PASS_COUNT" -ge 3 ]; then
      break
    fi
  else
    PASS_COUNT=0
    echo "Probe #${i}: waiting (${BODY})"
  fi
  sleep 1
done

T1=$(date +%s)
test "$PASS_COUNT" -ge 3
echo "FAILOVER_PROMOTE_OK | RTO=$((T1 - T0))s"
