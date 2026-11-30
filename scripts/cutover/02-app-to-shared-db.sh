#!/usr/bin/env bash
# Step 2: point the Kubernetes app at the legacy database, and start
# replicating that database into the in-cluster Postgres.
#
# Why: if both stacks take traffic but write to different databases, the data
# splits in two. So we move COMPUTE first (both stacks share db-vm), and move
# DATA later in one controlled step (04-db-cutover.sh).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

log "GitOps: urlshort-dev -> external database $DB_IP"
gitops_set cutover-dbhost host "\"$DB_IP\"" "cutover: point k8s app at legacy db-vm"

log "Publisher (db-vm): allow replication and publish the links table"
psql_vm "ALTER ROLE urlshort REPLICATION"
psql_vm "SELECT 1 FROM pg_publication WHERE pubname='urlshort_pub'" | grep -q 1 \
  || psql_vm "CREATE PUBLICATION urlshort_pub FOR TABLE links"

log "Subscriber (in-cluster Postgres): empty the table, then subscribe"
echo "In-cluster rows before truncate (Phase 4 test data): $(rows_k8s 2>/dev/null || echo 0)"
psql_k8s "CREATE TABLE IF NOT EXISTS links (code TEXT PRIMARY KEY, url TEXT NOT NULL, served_by TEXT NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT now())"
if psql_k8s "SELECT 1 FROM pg_subscription WHERE subname='urlshort_sub'" | grep -q 1; then
  echo "subscription already exists"
else
  psql_k8s "TRUNCATE links"
  psql_k8s "CREATE SUBSCRIPTION urlshort_sub CONNECTION 'host=$DB_IP port=5432 dbname=urlshort user=urlshort password=$DB_PASSWORD' PUBLICATION urlshort_pub"
fi

log "Waiting for the initial copy to finish"
until [[ "$(psql_k8s "SELECT count(*) FROM pg_subscription_rel WHERE srsubstate <> 'r'")" == "0" ]]; do sleep 2; done
echo "rows: VM=$(rows_vm)  k8s=$(rows_k8s)   (k8s keeps catching up while load runs)"

cat <<EOF

Replication is streaming. Now shift traffic, watching Grafana between steps:
  scripts/cutover/set-weights.sh 90 10
  scripts/cutover/set-weights.sh 50 50
  scripts/cutover/set-weights.sh 0 100
Rollback at any point here = scripts/cutover/set-weights.sh 100 0
Then: scripts/cutover/04-db-cutover.sh
EOF
