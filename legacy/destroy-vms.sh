#!/usr/bin/env bash
# Tear down the legacy VMs. Do this only after the cutover is done
# (or when you want to rebuild Phase 1 from scratch).
set -euo pipefail
multipass delete --purge app-vm db-vm 2>/dev/null || true
echo "Legacy VMs removed."
