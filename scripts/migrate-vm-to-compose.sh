#!/usr/bin/env bash
# Phase 2 data migration: dump/restore ("offline" migration).
# Freeze writes on the VM -> pg_dump -> pg_restore into Compose -> verify.
# Measures the write-downtime window so you can compare it with Phase 6.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="$ROOT/legacy/.ssh/id_ed25519"
DB_IP=$(awk '/^db-vm/{split($2,a,"="); print a[2]}' "$ROOT/ansible/inventory/hosts.ini")
DUMP=/tmp/urlshort.dump
export PGPASSWORD=urlshort-lab-password

ssh_db() { ssh -q -o StrictHostKeyChecking=no -i "$KEY" "ubuntu@$DB_IP" "$@"; }
count_vm() { ssh_db "sudo -u postgres psql -tAc 'SELECT count(*) FROM links' urlshort"; }
count_compose() { docker compose -f "$ROOT/docker/compose.yaml" exec -T db psql -U urlshort -tAc 'SELECT count(*) FROM links' urlshort; }

echo "==> Freezing writes on the VM app (READ_ONLY=true)"
start=$(date +%s)
(cd "$ROOT/ansible" && ansible-playbook site.yml --limit app -e app_read_only=true >/dev/null)

echo "==> Dumping from db-vm ($DB_IP)"
ssh_db "sudo -u postgres pg_dump -Fc urlshort" > "$DUMP"
echo "    rows on VM: $(count_vm)"

echo "==> Restoring into the Compose database"
docker compose -f "$ROOT/docker/compose.yaml" up -d db
until docker compose -f "$ROOT/docker/compose.yaml" exec -T db pg_isready -U urlshort -q; do sleep 1; done
docker compose -f "$ROOT/docker/compose.yaml" exec -T db \
  pg_restore -U urlshort -d urlshort --clean --if-exists --no-owner < "$DUMP"

echo "==> Starting the Compose app stack"
docker compose -f "$ROOT/docker/compose.yaml" up -d --build
end=$(date +%s)

vm=$(count_vm); compose=$(count_compose)
echo
echo "rows VM=$vm  Compose=$compose"
[[ "$vm" == "$compose" ]] && echo "OK: row counts match" || { echo "MISMATCH - investigate before switching traffic"; exit 1; }
echo "Write downtime: $((end - start))s  (writes were frozen the whole time)"
echo
echo "Next: point traffic at http://localhost:8081, then unfreeze the VM only if rolling back:"
echo "  (cd ansible && ansible-playbook site.yml --limit app -e app_read_only=false)"
