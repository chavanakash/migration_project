#!/usr/bin/env bash
# Step 1: make the legacy DB able to publish changes, and prove Kubernetes can reach it.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

log "Enable wal_level=logical on db-vm (a config change committed to Git, then applied)"
sed -i '' -E 's/^postgres_wal_level: .*/postgres_wal_level: logical/' "$ROOT/ansible/inventory/group_vars/all.yml"
(cd "$ROOT/ansible" && ansible-playbook site.yml --limit db)
echo "wal_level is now: $(psql_vm 'SHOW wal_level')"

log "Can a pod in the cluster reach db-vm ($DB_IP:5432)?"
kubectl -n "$NS" run pgcheck --rm -i --restart=Never --image=postgres:16-alpine -- \
  pg_isready -h "$DB_IP" -p 5432 -t 5

log "Starting the cutover load balancer on localhost:8090 (100% VM)"
"$(dirname "$0")/set-weights.sh" 100 0

cat <<EOF

Ready. Next:
  1. In another terminal start load:   python3 scripts/loadgen.py --url http://localhost:8090 --rps 10
  2. Then run:                         scripts/cutover/02-app-to-shared-db.sh
EOF
