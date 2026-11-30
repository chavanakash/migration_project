# urlshort migration lab

Migrate a stateful app from **legacy VMs → Docker → Kubernetes (Helm + Argo CD)**
and finish with a **zero-data-loss online cutover**, with observability throughout.

```mermaid
flowchart LR
  subgraph P1[Phase 1 · Legacy]
    N[nginx] --> A[gunicorn<br/>systemd] --> D[(Postgres<br/>db-vm)]
  end
  subgraph P2[Phase 2 · Compose]
    N2[nginx] --> A2[app container] --> D2[(postgres container)]
  end
  subgraph P4[Phase 4-6 · Kubernetes]
    T[Traefik] --> S[Service] --> Pods[Deployment + HPA] --> SS[(StatefulSet + PVC)]
    Argo[Argo CD] -. syncs from Git .-> Pods
    Prom[Prometheus/Grafana/Loki] -. scrapes .-> Pods
  end
  P1 -- dump/restore --> P2
  P1 -- logical replication + weighted LB --> P4
```

## Stack

| Concern | Tool |
|---|---|
| Legacy VMs | Multipass (Ubuntu 24.04) + Ansible |
| Containers | Docker, multi-stage build, non-root, Trivy |
| CI | GitHub Actions → GHCR |
| Cluster | kind (1 control plane + 2 workers) |
| Ingress | Traefik |
| Packaging | **Helm** (`helm/urlshort`, dev/prod values) |
| Delivery | **Argo CD** (app-of-apps, auto-sync, self-heal) |
| Metrics / alerts | kube-prometheus-stack (ServiceMonitor + PrometheusRule from the chart) |
| Logs | Loki + Grafana Alloy |
| Cutover | nginx weighted LB + PostgreSQL logical replication |
| IaC | Terraform (kind + Helm providers) |

## Prerequisites (macOS, Apple Silicon)

Already installed on this machine: `docker kind kubectl helm terraform argocd trivy`.

```bash
brew install --cask multipass
brew install ansible
```

**Docker Desktop memory:** it is set to about 4 GB right now. Raise it to **8 GB**
(Settings → Resources) before Phase 5, because Prometheus, Grafana, Loki and Argo CD together need about 3 GB.

## One-time setup

1. Push this folder to a **public** GitHub repo named `migration_project`.
   Argo CD pulls from it, and the CI publishes the image to GHCR.
2. Run `scripts/set-repo.sh <your-github-user>`, then commit and push.
3. After the first CI run, open GitHub → Packages → `urlshort` → Package settings
   and set the visibility to **Public** so kind can pull the image without credentials.

## Phases

| Phase | Do | Read / fill in |
|---|---|---|
| 0 · Plan | Read the risks and runbook | `docs/MIGRATION.md` |
| 1 · Legacy | `make vms`, build by hand, then `make ansible` | `docs/phase-1-manual.md` |
| 2 · Containers | `make compose`, `make migrate-compose`, `make scan` | record the downtime in MIGRATION.md |
| 3 · CI | push to `main`, then watch Actions build, scan, push and bump the tag | `.github/workflows/ci.yml` |
| 4 · Kubernetes | `make cluster`, then break things | `docs/INCIDENTS.md` |
| 5 · Observability | already deployed by Argo CD (`argocd/apps/`) | Grafana → "urlshort - migration dashboard" |
| 6 · Cutover | see below | MIGRATION.md §6–7 |
| 7 · IaC | `make clean-cluster && make cluster-tf` | `terraform/` |

### URLs (once the cluster is up)

| | |
|---|---|
| App | http://urlshort.localtest.me:8080 |
| Argo CD | http://argocd.localtest.me:8080 (admin / `make argocd-password`) |
| Grafana | http://grafana.localtest.me:8080 (admin / admin) |
| Cutover LB | http://localhost:8090 |
| Compose stack | http://localhost:8081 |

`*.localtest.me` resolves to 127.0.0.1, so no `/etc/hosts` edits are needed.

### Phase 6: the cutover

```bash
make cutover-prepare                    # logical WAL on db-vm, reachability check, LB at 100% VM
make load                               # second terminal: keep this running throughout
make cutover-shared-db                  # k8s app -> VM db (via Git), replication VM db -> k8s db
scripts/cutover/set-weights.sh 90 10    # watch Grafana and the loadgen output between steps
scripts/cutover/set-weights.sh 50 50
scripts/cutover/set-weights.sh 0 100
make cutover-db                         # freeze -> drain -> checksum -> switch DB -> unfreeze
make verify                             # every link created during the run still resolves
```
At any point before `make cutover-db`, run `make rollback` to send all traffic back to the VM.

Why the order is **compute first, data second:** if both stacks took traffic
while writing to different databases, the data would split in two. Sharing
`db-vm` during the traffic shift and then moving the data in one short,
verified step avoids that.

## Repo layout

```
app/            Flask app, tests, Dockerfile
legacy/         Multipass VM scripts + cloud-init
ansible/        roles: postgres, app, nginx
docker/         Phase 2 Compose stack
.github/        CI pipeline (test, scan, push, GitOps bump)
k8s/            kind config + bootstrap values (Traefik, Argo CD)
helm/urlshort/  the app chart (+ Postgres, ServiceMonitor, alerts, dashboard)
argocd/         root app-of-apps + apps/ (urlshort, metrics-server, monitoring)
cutover/        weighted nginx LB
scripts/        bootstrap, migrations, cutover, loadgen, verify
terraform/      Phase 7 bootstrap as code
docs/           MIGRATION.md, INCIDENTS.md, phase-1-manual.md
```

## Lab shortcuts that would be wrong in production

- Passwords are in plain text in Git and Ansible vars. Use Ansible Vault and External Secrets / Sealed Secrets instead.
- Postgres runs as a single StatefulSet pod. Use a managed DB or CloudNativePG instead.
- The `latest` tag appears before the first CI run. CI replaces it with `sha-xxxxxxx`.
- Argo CD and Grafana use HTTP with default credentials.
