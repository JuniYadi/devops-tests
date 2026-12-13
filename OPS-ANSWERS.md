# Operations Answers

## 1. EKS 1.33 → 1.35 upgrade

Upgrade one minor at a time (1.33 → 1.34 → 1.35). Before each step, check EKS notices and use Pluto to find deprecated APIs. Confirm VPC CNI, CoreDNS, kube-proxy, EBS/EFS CSI, and third-party Helm components (for example cert-manager, Istio, Rancher) support the target version and permitted version skew. Check PDBs and readiness probes, ensure replicas can remain available while nodes drain, and verify surge capacity (subnet IPs, compute quota, and autoscaler headroom).

For each minor: upgrade the control plane, then compatible managed add-ons, then replace worker nodes in small, drainable batches. Respect EKS add-on and Kubernetes version-skew guidance; do not move nodes beyond supported skew. At each stage use rollout gates: wait for control-plane/add-on update success; verify node Ready status, pod readiness, PDB allowance, and no worsening scheduling or service health in Grafana before continuing. Pause/rollback the rollout on failed gates; record changes in Terraform.

Three explicit risks: (1) API removals or component version incompatibility can break workloads; (2) insufficient surge/IP capacity or tight PDBs can stall drains and rescheduling; (3) CSI/IAM/configuration faults can disrupt volume attachment or add-on operation.

## 2. Spot reclaim alerts

Use AWS Node Termination Handler (NTH) to detect reclaim/termination signals, drain the affected node, and notify a webhook. Route a verified reclaim signal to a lower-urgency notification and inhibit only the matching `KubeNodeUnreachable` alert for that same node for a bounded window (for example, start testing with 10 minutes, then tune from observed event-to-termination timing). Do not suppress the alert globally. Keep paging for unexpected node-unreachable failures, service/SLO impact, or failed rescheduling/unschedulable workloads; retain separate Grafana alerts for node and service health. The interval is a starting point, not a measured threshold.

## 3. Cloudflare and slow HTML

1. Reproduce with repeated requests to the affected URL and inspect response headers, e.g. `for i in 1 2 3; do curl -sS -D - -o /dev/null https://example.com/page; done`. Compare `CF-Cache-Status`, `Age`, `Cache-Control`, `Set-Cookie`, and `Vary` across responses; account for cookie/auth state and request variation.
2. In Cloudflare, inspect matching cache rules and HTML TTL/“Cache Everything” settings, rule order, and bypasses. Ensure authenticated or personalized HTML is bypassed and not shared-cached; do not cache private HTML. Check origin cache directives and whether cookies or `Vary` make responses user-specific.
3. Compare edge and origin behavior safely: request the origin directly only through an approved, access-controlled route (preserve the intended Host/TLS name where possible); do not expose or publish the origin address or weaken its access controls. Compare status, headers, and timing.
4. After any justified rule/configuration change, repeat the same requests and verify expected cache status and content isolation. Re-measure TTFB and LCP under comparable conditions to determine whether the change improved the user-visible latency.

## 4. EKS application secrets

For multiple production EKS clusters, ESO is a reasonable default: it reads AWS Secrets Manager and syncs values into Kubernetes Secrets, which applications can consume through standard Kubernetes interfaces. Its tradeoff is that secret material exists in the cluster API (protect with encryption at rest, RBAC, and namespace controls), and refresh is asynchronous. Rotation updates the Kubernetes Secret, but environment variables in running pods do not change; applications need a restart/reload mechanism. CSI mounts secrets into pod volumes without creating a Kubernetes Secret, reducing that copy, but require CSI/IAM setup and applications must read mounted files; rotation support and application reload behavior must be configured and verified. For this startup, I would choose ESO with AWS Secrets Manager: it provides a familiar Kubernetes Secret interface across clusters and centralizes rotation and access policy. I would enable EKS envelope encryption, tightly scope IAM roles and Kubernetes RBAC, restrict secret access by namespace, and configure a restart/reload mechanism for rotated values. I would choose CSI instead where avoiding a Kubernetes Secret copy is a stronger requirement and the application can reliably consume mounted files. The choice depends on exposure boundaries and consumption/rotation needs, not on an assumption that either mechanism automatically reloads every application.
