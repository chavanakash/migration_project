# Shortcuts for each phase. Read the script behind a target before running it.
.PHONY: help test vms ansible compose migrate-compose scan cluster cluster-tf \
        argocd-password cutover-prepare cutover-shared-db cutover-db rollback \
        load verify clean-cluster clean-vms

help:  ## list targets
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-20s %s\n", $$1, $$2}'

# ---------- app ----------
test:  ## run unit tests + lint locally
	cd app && python3 -m venv .venv && .venv/bin/pip -q install -r requirements-dev.txt \
	  && .venv/bin/ruff check . && .venv/bin/pytest -q

# ---------- Phase 1: legacy VMs ----------
vms:  ## create app-vm and db-vm with Multipass
	legacy/create-vms.sh

ansible:  ## configure the VMs (idempotent - run it twice)
	cd ansible && ansible-galaxy collection install -r requirements.yml && ansible-playbook site.yml

# ---------- Phase 2: containers ----------
compose:  ## run the stack in Docker Compose on :8081
	docker compose -f docker/compose.yaml up -d --build

migrate-compose:  ## dump/restore the VM database into Compose
	scripts/migrate-vm-to-compose.sh

scan:  ## build and scan the image like CI does
	docker build -t urlshort:local app
	trivy image --ignore-unfixed --severity HIGH,CRITICAL urlshort:local

# ---------- Phase 4/5: Kubernetes + GitOps ----------
cluster:  ## kind + Traefik + Argo CD + root app (script)
	scripts/bootstrap-cluster.sh

cluster-tf:  ## same as 'cluster' but with Terraform (Phase 7)
	cd terraform && terraform init && terraform apply

argocd-password:  ## print the Argo CD admin password
	@kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

# ---------- Phase 6: cutover ----------
cutover-prepare:  ## logical WAL, connectivity check, start LB on :8090
	scripts/cutover/01-prepare.sh

cutover-shared-db:  ## k8s app -> VM db, start replication
	scripts/cutover/02-app-to-shared-db.sh

cutover-db:  ## freeze, drain, verify, switch database
	scripts/cutover/04-db-cutover.sh

rollback:  ## all traffic back to the VM
	scripts/cutover/rollback.sh

load:  ## steady write/read load through the LB
	python3 scripts/loadgen.py --url http://localhost:8090 --rps 10

verify:  ## prove every created link still resolves
	python3 scripts/verify_codes.py --url http://localhost:8090

# ---------- teardown ----------
clean-cluster:  ## delete the kind cluster
	kind delete cluster --name migration-lab

clean-vms:  ## delete the legacy VMs
	legacy/destroy-vms.sh
