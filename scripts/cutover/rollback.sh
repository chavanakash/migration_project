#!/usr/bin/env bash
# Rollback BEFORE the database switch: send all traffic back to the VM and
# unfreeze it. The VM database is still the source of truth, so nothing is lost.
#
# Rollback AFTER the database switch is harder: new writes exist only in the
# in-cluster DB. You would need reverse replication (k8s -> VM) set up
# beforehand - a good stretch goal, and a good interview story.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

log "Unfreeze the VM app"
(cd "$ROOT/ansible" && ansible-playbook site.yml --limit app -e app_read_only=false >/dev/null)

log "All traffic -> VM"
"$(dirname "$0")/set-weights.sh" 100 0

log "Unfreeze Kubernetes (still pointed at the VM database)"
gitops_set cutover-readonly readOnly false "rollback: unfreeze writes"

echo "Rolled back. Note what went wrong in docs/MIGRATION.md before trying again."
