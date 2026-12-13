# Troubleshooting challenge

This guide records the observed state after applying the supplied broken manifest. Observations are evidence from the listed Kubernetes commands; manifest-only findings are identified as such. A proposed fix is not evidence that the workload has passed verification. Run `./troubleshoot/verify.sh` after applying `troubleshoot/fixed-app.yaml` before claiming success.

## Reproduce and inspect

From the repository root, apply the challenge manifest:

```sh
kubectl apply -f troubleshoot/broken-app.yaml
```

Inspect resources and scheduling:

```sh
kubectl -n troubleshoot get deployments,svc,cm,networkpolicy
kubectl -n troubleshoot get pods -o wide
kubectl -n troubleshoot describe deployments
kubectl -n troubleshoot describe pods
kubectl -n troubleshoot get endpoints
kubectl -n troubleshoot get service web-svc -o yaml
kubectl -n troubleshoot get networkpolicy default-deny -o yaml
kubectl -n troubleshoot get configmap web-config -o yaml
kubectl -n troubleshoot get events --sort-by=.lastTimestamp
kubectl get nodes -L acme.io/capacity,acme.io/node-type
kubectl describe nodes
```

The assignment's `troubleshoot/prepare.sh` sets the node labels and taints that provide placement context. The commands above capture workload status, service selection, policy/configuration, events, and node capacity/taints; the diagnosis below distinguishes what those observations establish from what is only apparent in the manifest.

## Findings and fixes

### Web pods cannot be scheduled: 16 GiB memory request

**Observed symptom:** `kubectl -n troubleshoot get pods -o wide` shows the `web` pods as `Pending`. `kubectl -n troubleshoot describe pods` (and the deployment description/events) reports `Insufficient memory`; node details and `kubectl describe nodes` show why the 16 GiB request cannot be placed on the available nodes.

**Root cause:** `troubleshoot/broken-app.yaml` requests and limits `memory: 16Gi` for each web container, far beyond the available node capacity for this workload.

**Fix:** In `troubleshoot/fixed-app.yaml`, use a realistic request and limit (`64Mi` and `128Mi`, respectively), retaining the CPU settings. The scheduling observation motivates the resource correction; a successful schedule must still be confirmed after applying the fixed manifest.

### AI pod cannot match a node

**Observed symptom:** The `ai-inference` pod is `Pending`. `kubectl -n troubleshoot describe pods` / deployment events report node selector mismatch and an untolerated GPU taint. `kubectl get nodes -L acme.io/capacity,acme.io/node-type` and `kubectl describe nodes` expose the actual labels and taint.

**Root cause:** The broken manifest selects `node-type: gpu`, but the prepared node label is `acme.io/node-type=gpu`. It also has no toleration for `nvidia.com/gpu=true:NoSchedule`.

**Fix:** `troubleshoot/fixed-app.yaml` selects `acme.io/node-type: gpu` and adds a matching `Equal` toleration for key `nvidia.com/gpu`, value `"true"`, effect `NoSchedule`. This changes the workload, not node labels or taints.

### Service selector does not select web pods; target port is wrong

**Observed symptom:** `kubectl -n troubleshoot get endpoints` shows no endpoints for `web-svc`. `kubectl -n troubleshoot get service web-svc -o yaml` shows selector `app: webapp` and `targetPort: 8080`, while the web pod labels and container port in `broken-app.yaml` are `app: web` and `80`.

**Root cause:** The selector does not match the web pod labels, so the Service has no selected backends. Independently, its target port `8080` does not match nginx's container port `80`.

**Fix:** In `troubleshoot/fixed-app.yaml`, select `app: web` and set `targetPort: 80`. Recheck endpoints after applying; the original empty-endpoints observation does not establish post-fix connectivity.

### Web health probes target the wrong port

**Observed symptom / evidence:** The `broken-app.yaml` manifest declares nginx's container port as `80` but configures both HTTP liveness and readiness probes on `8080`. This is a static manifest finding; the pods are Pending from the memory request, so probe failures were not observed at runtime.

**Root cause:** Both probes target a port nginx is not configured to serve in this manifest.

**Fix:** The fixed manifest points liveness and readiness probes to port `80`. Confirm probe health after the pods are running.

### Web volume references a nonexistent ConfigMap

**Observed symptom / evidence:** `kubectl -n troubleshoot get configmap web-config -o yaml` shows the existing ConfigMap named `web-config`; the `broken-app.yaml` volume refers to `web-conf`. This is a static name mismatch (the Pending pods cannot establish a runtime mount failure).

**Root cause:** The pod volume references a different ConfigMap name from the resource provided by the manifest.

**Fix:** The fixed manifest references `web-config`, matching the ConfigMap name.

### Default-deny policy requires explicit least-privilege paths

**Observed evidence:** `kubectl -n troubleshoot get networkpolicy default-deny -o yaml` shows a policy selecting all namespace pods and denying ingress and egress unless another policy allows the relevant traffic. The manifest's default-deny therefore isolates both directions. No NetworkPolicy-induced timeout is claimed as observed here.

**Root cause:** Keeping default-deny without additive rules would block smoke-client traffic to web and the smoke client's required DNS resolution/connection path.

**Fix:** Keep `default-deny` and add the narrow policies in `troubleshoot/fixed-app.yaml`: `allow-smoke-to-web` permits ingress from pods labeled `app: smoke-client` to web on TCP 80; `allow-smoke-egress` permits the smoke client to web on TCP 80 and DNS (UDP/TCP 53) to kube-dns pods in `kube-system`. These are intended allow paths; successful smoke connectivity still requires verification in the prepared cluster.

### Nginx image tag requires registry verification

**Evidence:** `troubleshoot/broken-app.yaml` specifies `nginx:1.25.99` and `busybox:1.36`. These are static manifest observations. The recorded diagnosis does not establish whether either tag was available from a registry or whether an image pull failed.

**Root cause / fix status:** Registry availability was not verified in the recorded evidence, so an image-pull error is not claimed. The fixed manifest uses `nginx:1.31.11` and `busybox:1.37.0`. These versions are the documented expected replacements; no runtime image-pull result is inferred from the manifest change.

## Verification

After applying the corrected manifest, run the challenge verifier:

```sh
kubectl apply -f troubleshoot/fixed-app.yaml
./troubleshoot/verify.sh
```

Report `PASS` only if the verifier actually prints `PASS`. The fixes above describe intended configuration; they are not a substitute for that runtime check.

**Historical result:** Existing work notes report that `./scripts/30-troubleshoot.sh` applied `fixed-app.yaml` and `verify.sh` printed `PASS` (7/7 checks) on a local k3d cluster. This is not a fresh run in this documentation task.
