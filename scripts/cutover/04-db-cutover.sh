#!/usr/bin/env bash
# Step 4: move the DATA. 100% of traffic must already be on Kubernetes.
#   freeze writes -> wait for replication to drain -> verify -> switch DB -> unfreeze
# Reads keep working throughout; writes get a 503 for the freeze window.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

grep -q "server $APP_IP:80 down" "$ROOT/cutover/lb/nginx.conf" \
  || { echo "Shift all traffic first: scripts/cutover/set-weights.sh 0 100"; exit 1; }

start=$(date +%s)

log "Freeze writes (READ_ONLY=true) on Kubernetes and on the idle VM"
gitops_set cutover-readonly readOnly true "cutover: freeze writes"
(cd "$ROOT/ansible" && ansible-playbook site.yml --limit app -e app_read_only=true >/dev/null)

log "Wait for replication to drain"
for _ in $(seq 1 60); do
  vm=$(rows_vm); k8s=$(rows_k8s)
  echo "rows VM=$vm k8s=$k8s"
  [[ "$vm" == "$k8s" ]] && break
  sleep 2
done
[[ "$vm" == "$k8s" ]] || { echo "Replication did not catch up. ROLLBACK: scripts/cutover/rollback.sh"; exit 1; }

log "Verify content, not just counts"
sum_vm=$(psql_vm "SELECT md5(string_agg(code||url, ',' ORDER BY code)) FROM links")
sum_k8s=$(psql_k8s "SELECT md5(string_agg(code||url, ',' ORDER BY code)) FROM links")
[[ "$sum_vm" == "$sum_k8s" ]] || { echo "Checksum mismatch! ROLLBACK: scripts/cutover/rollback.sh"; exit 1; }
echo "checksums match: $sum_k8s"

log "Detach the subscription - the in-cluster DB becomes the primary"
psql_k8s "ALTER SUBSCRIPTION urlshort_sub DISABLE"
psql_k8s "ALTER SUBSCRIPTION urlshort_sub SET (slot_name = NONE)"
psql_k8s "DROP SUBSCRIPTION urlshort_sub"
psql_vm "SELECT pg_drop_replication_slot('urlshort_sub') FROM pg_replication_slots WHERE slot_name='urlshort_sub'" >/dev/null

log "Switch to the in-cluster DB and unfreeze, in ONE commit"
sed -i '' -E "s|^([[:space:]]*readOnly:).*# @cutover-readonly$|\1 false  # @cutover-readonly|" "$VALUES"
gitops_set cutover-dbhost host '""' "cutover: switch to in-cluster database, unfreeze writes"

end=$(date +%s)
echo
echo "Write-freeze window: $((end - start))s.  Database migrated."
echo "Leave the VMs running (read-only) for a few days as the fallback, then: legacy/destroy-vms.sh"
