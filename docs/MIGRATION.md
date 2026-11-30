# Migration plan: urlshort, from VMs to Kubernetes

> Fill in the blanks (`___`) as you go. This document is the main deliverable of
> the project; the code exists to support it.

## 1. Current state

| Component | Where | Notes |
|---|---|---|
| App (Flask + gunicorn, systemd) | `app-vm` | nginx reverse proxy on :80 |
| PostgreSQL 16 | `db-vm` | single node, no replica, no tested backups |
| Deploys | manual SSH, later Ansible | no CI, no image, no rollback path |
| Monitoring | none | find out about problems from users |

## 2. Target state

| Component | Where |
|---|---|
| App | Kubernetes Deployment (HPA, probes, PDB), built by CI, deployed by Argo CD |
| PostgreSQL | StatefulSet with a PVC (production: managed DB or CloudNativePG) |
| Ingress | Traefik |
| Deploys | Git commit → GitHub Actions → GHCR → Argo CD sync |
| Observability | Prometheus, Grafana, Alertmanager, Loki, Alloy |

## 3. Why move?

- ___ (for example: no repeatable deploys, no self-healing, VM patching toil)

## 4. Risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Data loss during the DB move | M | High | Logical replication, plus count **and checksum** verification before the switch, plus `verify_codes.py` |
| Split brain (writes land in two DBs) | M | High | Move compute first (both stacks share `db-vm`), then data in one step |
| Sequence/ID collisions after the move | L | High | Text primary keys; logical replication doesn't copy sequences |
| Cluster can't reach the legacy DB | M | Med | Checked by `01-prepare.sh` before anything changes |
| New stack is slower | M | Med | Shift weights gradually and compare p95 in Grafana at each step |
| Config drift between VM and k8s | M | Med | Both stacks run the same code; config comes from one place per stack |

## 5. Success criteria

- [ ] 0 links lost (`make verify` passes)
- [ ] Write-freeze window under ___ s
- [ ] Read availability 100% through the cutover
- [ ] p95 latency on k8s ≤ VM p95 + 20%

## 6. Runbook

### Phase 2: VM → Compose (offline)
`make migrate-compose`. Record the downtime: ___ s. **Lesson:** dump/restore downtime grows with data size, so it doesn't work for large databases.

### Phase 6: VM → Kubernetes (online)
| # | Step | Command | Rollback |
|---|---|---|---|
| 1 | Logical WAL, connectivity, start LB | `make cutover-prepare` | none needed |
| 2 | Start load in a second terminal | `make load` | – |
| 3 | k8s app → VM DB, start replication | `make cutover-shared-db` | revert the commit |
| 4 | Shift traffic 90/10 → 50/50 → 0/100 | `scripts/cutover/set-weights.sh 90 10` … | `make rollback` |
| 5 | Freeze, drain, verify, switch DB | `make cutover-db` | before the switch: `make rollback`; after it: needs reverse replication |
| 6 | Prove no data loss | `make verify` | – |
| 7 | Keep the VMs read-only for N days, then remove them | `make clean-vms` | – |

**Go/no-go at every weight step:** 5xx ratio < 1%, p95 within target, no pod restarts.

## 7. Results

| Metric | Phase 2 (dump/restore) | Phase 6 (replication) |
|---|---|---|
| Write downtime | ___ s | ___ s |
| Read downtime | ___ s | ___ s |
| Rows lost | ___ | ___ |
| 5xx during cutover | ___ | ___ |

## 8. What I'd do differently

- ___
