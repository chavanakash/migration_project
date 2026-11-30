# shellcheck shell=bash disable=SC2034
# Shared helpers for the Phase 6 cutover scripts. Source, don't run.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KEY="$ROOT/legacy/.ssh/id_ed25519"
INV="$ROOT/ansible/inventory/hosts.ini"
VALUES="$ROOT/helm/urlshort/values-dev.yaml"
NS=urlshort
PG_POD=urlshort-postgres-0
DB_PASSWORD=urlshort-lab-password

host_ip() { awk -v h="$1" '$1==h {split($2,a,"="); print a[2]}' "$INV"; }
APP_IP=$(host_ip app-vm)
DB_IP=$(host_ip db-vm)

ssh_db() { ssh -q -o StrictHostKeyChecking=no -i "$KEY" "ubuntu@$DB_IP" "$@"; }
psql_vm() { ssh_db "sudo -u postgres psql -v ON_ERROR_STOP=1 -tA -d urlshort -c \"$1\""; }
psql_k8s() { kubectl -n "$NS" exec -i "$PG_POD" -- psql -v ON_ERROR_STOP=1 -U urlshort -tA -d urlshort -c "$1"; }

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

# GitOps change: edit the marked line in values-dev.yaml, commit, push,
# ask Argo CD to refresh, then wait for the rollout. No kubectl edits:
# selfHeal would revert them.
gitops_set() {
  local marker=$1 key=$2 value=$3 msg=$4
  sed -i '' -E "s|^([[:space:]]*${key}:).*# @${marker}$|\1 ${value}  # @${marker}|" "$VALUES"
  git -C "$ROOT" add "$VALUES"
  git -C "$ROOT" commit -q -m "$msg" || { echo "(no change)"; return 0; }
  git -C "$ROOT" push -q
  local rev; rev=$(git -C "$ROOT" rev-parse HEAD)
  kubectl -n argocd annotate application urlshort-dev argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  echo -n "waiting for Argo CD to sync ${rev:0:7}"
  until [[ "$(kubectl -n argocd get application urlshort-dev -o jsonpath='{.status.sync.revision}')" == "$rev" ]]; do
    echo -n "."; sleep 3
  done
  echo
  kubectl -n "$NS" rollout status deploy/urlshort --timeout=180s
}

rows_vm() { psql_vm "SELECT count(*) FROM links"; }
rows_k8s() { psql_k8s "SELECT count(*) FROM links"; }
