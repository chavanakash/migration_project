# Break-it lab (Phase 4)

Break things on purpose, debug them **before** reading the hint, then write a
short postmortem for each one. The cluster is GitOps-managed, so make each
breaking change **in Git** (selfHeal reverts `kubectl edit` in about a minute,
which is itself worth seeing once).

Debugging toolkit:
```bash
kubectl -n urlshort get pods,svc,endpointslices,ingress
kubectl -n urlshort describe pod <pod>      # look at Events at the bottom
kubectl -n urlshort logs <pod> --previous   # logs from the crashed container
kubectl -n urlshort get events --sort-by=.lastTimestamp
kubectl top pods -n urlshort
```

---

## 1. OOMKilled
**Break:** set `resources.limits.memory: 40Mi` in `values-dev.yaml`.
**Symptoms to find:** ___
<details><summary>Hint</summary>`describe pod` shows Last State: Terminated, Reason: OOMKilled, exit code 137. The restart count climbs and the UrlshortPodRestarting alert fires.</details>

**Root cause:** ___ **Fix:** ___ **Prevention:** ___

## 2. Service with no endpoints
**Break:** in `templates/service.yaml`, change the selector to `app.kubernetes.io/component: api`.
**Symptoms:** ___
<details><summary>Hint</summary>Pods are Running and Ready, but Traefik returns 503/404. `kubectl get endpointslices` shows no addresses. The labels don't match.</details>

## 3. Readiness probe failing
**Break:** set `probes.readiness.path: /nope`.
**Symptoms:** ___
<details><summary>Hint</summary>Pods are 0/1 READY but not restarting, because readiness doesn't restart pods (liveness does). With `maxUnavailable: 0`, the rollout stalls and the old pods keep serving. That is the safety net doing its job.</details>

## 4. Database pod deleted
**Break:** `kubectl -n urlshort delete pod urlshort-postgres-0`
**Question:** is your data still there? Why? What would happen if you deleted the PVC?
<details><summary>Hint</summary>The StatefulSet recreates the pod with the same name and re-attaches the same PVC. During the gap, `/readyz` fails, so the app pods go unready instead of serving errors.</details>

## 5. Bad image tag
**Break:** set `image.tag: "does-not-exist"`.
<details><summary>Hint</summary>The new pod shows ErrImagePull, then ImagePullBackOff. The old ReplicaSet keeps serving (maxUnavailable: 0). Roll back with `git revert`, not `kubectl rollout undo`, because Argo CD would undo your undo.</details>

## 6. Wrong database password
**Break:** change `database.password` only in the app's Secret (hint: break the chart on purpose).
<details><summary>Hint</summary>Liveness passes (`/healthz` doesn't touch the DB), readiness fails, and logs show `password authentication failed`. This is why the two probes check different things.</details>

---

## Postmortem template
```
Title:
Impact:          who/what was affected, for how long
Detection:       how did you notice? (alert? curl? Argo CD UI?)
Root cause:
Resolution:
What went well / badly:
Action items:
```
