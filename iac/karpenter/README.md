# Karpenter GPU inference (EKS)

Manifests: `ec2nodeclass-gpu.yaml` (one EC2NodeClass), `nodepool-gpu-spot.yaml` (weight 100, allows `spot` and `on-demand`), and `nodepool-gpu-on-demand.yaml` (weight 10, `on-demand` only). From the repository root, replace the `<CLUSTER_NAME>` and `<KARPENTER_NODE_ROLE>` placeholders, then apply with `kubectl apply -f iac/karpenter/`. Inference pods must tolerate `nvidia.com/gpu:NoSchedule` and request `nvidia.com/gpu`.

**Spot vs on-demand.** Spot GPUs are typically 60-70% cheaper, which matters because GPU cost dominates an inference bill. EC2 can reclaim a spot node with a two-minute notice, though, and GPU spot capacity for g5/g6 is thinner than for general-purpose instances. For inference that means in-flight requests can be cut off and a replacement node plus model load takes minutes. Karpenter prefers spot when a pool allows both, and falls back to on-demand when no spot offering is available. The weighted on-demand pool is a second tier that applies when the spot pool hits its limits. The fallback keeps the service available at a higher price. Run at least 2 replicas with a PodDisruptionBudget, short `terminationGracePeriodSeconds` and readiness-gated rollouts so a reclaimed node drains cleanly. Keep latency-critical or single-replica models on the on-demand pool (use a nodeSelector on `karpenter.sh/capacity-type: on-demand`). `consolidationPolicy: WhenEmpty` plus disruption budgets means Karpenter only removes GPU nodes with no workload pods and never moves running inference pods for cost reasons. Spot interruption and `expireAfter` still drain nodes, so pods must tolerate that.

## Sources (Karpenter docs, API `karpenter.sh/v1` and `karpenter.k8s.aws/v1`, checked against the current docs at https://karpenter.sh/docs/, which describe Karpenter v1.x)

- NodePools: https://karpenter.sh/docs/concepts/nodepools/
- EC2NodeClasses: https://karpenter.sh/docs/concepts/nodeclasses/
- Disruption: https://karpenter.sh/docs/concepts/disruption/
- Scheduling / GPU resources: https://karpenter.sh/docs/concepts/scheduling/
