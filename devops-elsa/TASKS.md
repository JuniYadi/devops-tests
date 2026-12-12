# Checklist assignment DevOps

Status di bawah membedakan implementasi file dari verifikasi runtime: file yang menunjukkan implementasi belum membuktikan bahwa perintah berhasil dijalankan. **Diimplementasikan** berarti artifact implementasi tersedia; **Sebagian** berarti implementasi/bukti terbatas dan requirement belum utuh; **Belum** berarti artifact implementasi atau evidence yang diminta tidak tersedia. Tidak ada status yang menyatakan keberhasilan runtime tanpa bukti runtime yang tersimpan.

## CORE — harness dan publikasi

- [x] **T-001** — **Diimplementasikan (runtime belum diverifikasi) — Golden Rule: Compose + cluster lokal ≥4 worker + toolbox berisi tools.** `docker-compose.yml` membangun toolbox, mengekspos port ingress, memasang scripts/troubleshoot read-only, dan memakai volume state. `README.md` menerangkan k3d dengan satu server dan empat agent; `toolbox/Dockerfile` adalah definisi image tool. Tidak ada bukti runtime terlampir.
- [ ] **T-002** — **Sebagian — repo publik tersedia, image belum terbit.** Repo publik: https://github.com/JuniYadi/devops-tests. Image aplikasi belum dipublikasikan ke GHCR; image tool lokal bukan image aplikasi publik.
- [x] **T-003** — **Selesai (diverifikasi lokal) — API Part 1.** `src/index.js` menyediakan `/healthz`, `/readyz`, `/metrics` dengan counter, serta `/api/quote` JSON dengan CPU work. Diuji pada image lokal read-only: kedua health endpoint `ok`, quote ~0,10 s, `http_requests_total` bertambah, user `bun` (uid 1000). Output tidak dikomit.
- [x] **T-004** — **Sebagian — implementasi Dockerfile dan publikasi tersedia, image belum dipublikasikan.** `Dockerfile` aplikasi multi-stage berjalan sebagai `bun`; `scripts/15-publish-image.sh` membangun multi-arch dan push SHA-tag. Tidak ada bukti image GHCR terbit atau validasi ukuran.
- [x] **T-005** — **Sebagian — numbered scripts dan bind mount tersedia.** Compose memasang scripts read-only; bootstrap, publish, deploy, reclaim, troubleshoot, dan runner tersedia. Idempotensi seluruh tahap belum terbukti melalui runtime.
- [x] **T-006** — **Sebagian — bootstrap menjalankan `troubleshoot/prepare.sh`.** `scripts/10-bootstrap.sh` memanggil `/workspace/troubleshoot/prepare.sh` setelah menunggu node Ready. `troubleshoot/prepare.sh` tersedia dan README menyatakan label/taint disimulasikan. Ini membuktikan wiring file, bukan bukti runtime bahwa label/taint berhasil pada eksekusi saat ini; runtime evidence belum dikomit.

## CORE — Part 2: GitOps, placement, reclaim

- [x] **T-007** — **Diimplementasikan (runtime belum diverifikasi) —** `scripts/20-deploy.sh` memasang ArgoCD dan membuat Application yang sync chart dari repo; belum ada bukti deploy/sync berhasil.
- [x] **T-008** — **Diimplementasikan (runtime belum diverifikasi) —** `chart/` menyediakan chart deployment, probes/resources/security context, Service, Ingress, HPA min 3, dan PDB. Tidak ada bukti workload runtime.
- [x] **T-009** — **Sebagian — konfigurasi placement diimplementasikan; penjadwalan belum diverifikasi.** Chart mempunyai deployment spot-preferred dan on-demand serta spread; tidak ada bukti runtime bahwa replicas terjadwal sesuai requirement.
- [x] **T-010** — **Diimplementasikan (drill runtime belum diverifikasi) —** `scripts/25-reclaim-drill.sh` melakukan curl loop, drain spot, menunggu rollout, dan meng-uncordon; tidak ada hasil runtime yang dikomit.
- [x] **T-011** — **Sebagian — jalur ingress dikonfigurasi, akses host belum dibuktikan.** Chart mendefinisikan Service dan Ingress, bootstrap mem-publish port 8080/8443; tidak ada hasil curl API dari host.

## CORE — Part 3: troubleshooting

- [x] **T-012** — **Sebagian — bahan challenge tersedia.** `troubleshoot/broken-app.yaml`, `prepare.sh`, `verify.sh`, dan `smoke-job.yaml` tersedia. `verify.sh` memeriksa default-deny, label/taint node, rollout `web` dan `ai-inference`, lokasi GPU, endpoint Service, serta smoke test.
- [x] **T-013** — **Selesai (diverifikasi lokal) — verifier PASS.** `scripts/30-troubleshoot.sh` menerapkan `fixed-app.yaml` dan `troubleshoot/verify.sh` mencetak `PASS` (7/7 pemeriksaan) pada cluster k3d ini. Output tidak dikomit.
- [x] **T-014** — **Selesai (diverifikasi lokal) —** `troubleshoot/fixed-app.yaml` diterapkan dan lolos `verify.sh`.
- [x] **T-015** — **Diimplementasikan — `TROUBLESHOOTING.md`** mendokumentasikan gejala, perintah diagnosis, root cause, dan fix; gejala Pending dan Service tanpa endpoint teramati langsung, sisanya ditandai temuan statis.

## CORE — dokumentasi dan disclosure

- [x] **T-016** — **Sebagian — README Quick start.** README memberi perintah yang tepat, prasyarat, serta konfigurasi/penerbitan image; Golden Rule belum terverifikasi dan memerlukan remote publik serta image GHCR.
- [x] **T-017** — **Diimplementasikan — diagram current dan target.** README menunjukkan jalur Compose/toolbox → cluster/node pools → ArgoCD → chart/app → ingress, dengan status implementasi yang membedakan target dari current.
- [x] **T-018** — **Diimplementasikan —** README merujuk skrip yang tersedia, termasuk publish/deploy/reclaim/troubleshooting dan menjelaskan fungsinya.
- [x] **T-019** — **Sebagian — keputusan dan trade-off.** `README.md` memuat keputusan bootstrap dan batasan, termasuk keterbatasan aplikasi/publikasi; keputusan seluruh solusi belum ada.
- [x] **T-020** — **Sebagian — troubleshooting reviewer.** `README.md` membahas port, resource/unduhan, state/ownership, dan arsitektur; belum membuktikan sistem aplikasi akhir.
- [ ] **T-021** — **Belum — bonus diagram AWS production.** Tidak ditemukan diagram EKS/nodepools/RDS/ingress-CDN/observability.
- [x] **T-022** — **Diimplementasikan — `AI-USAGE.md`** mencatat model sebagai assistant AI, prompt representatif yang benar-benar digunakan, serta contoh kesalahan ownership dan cara koreksinya; tidak mengklaim alat AI lain.

## Parts 4–6 — wajib pilih minimal satu track

Pilih dan selesaikan **setidaknya satu** track 4, 5, atau 6. Part 4 dan Part 5 memiliki artifact implementasi; status bukti dan verifikasi tiap requirement dicatat per butir di bawah. Workflow CI belum pernah dijalankan di GitHub Actions, dan manifest Karpenter belum divalidasi terhadap schema/cluster.

### Part 4 — CI/CD migration (opsi)

- [x] **T-023** — **Workflow diimplementasikan, belum dijalankan di GitHub Actions.** `.github/workflows/ci.yml` membangun image, memindai, dan pada push ke `main` mendorong multi-arch image ke GHCR dengan tag SHA penuh (serta `latest`). Belum ada bukti run atau publikasi image; green run belum terbukti.
- [x] **T-024** — **Gate diimplementasikan; scan diverifikasi lokal, workflow belum dijalankan.** Workflow memakai Semgrep `p/default` dan `p/javascript` dengan `--error`; Semgrep lokal pada `devops-elsa/src` menghasilkan 0 findings. Belum ada bukti job GitHub Actions berjalan.
- [x] **T-025** — **Diimplementasikan — `MIGRATION-NOTES.md`** membahas perubahan dari GitLab legacy, variables/secrets, OIDC, dan catatan bahwa workflow belum dijalankan.
- [x] **T-026** — **Trivy gate diimplementasikan, belum diverifikasi lewat workflow; cosign belum dikerjakan.** CI mengatur pemindaian HIGH/CRITICAL, tetapi belum ada run GitHub Actions untuk membuktikan hasilnya.

### Part 5 — IaC design (opsi)

- [ ] **T-027** — **Diimplementasikan, validasi terbatas — YAML Karpenter tersedia** untuk EC2NodeClass dan NodePools GPU spot/on-demand, termasuk weights dan taint `nvidia.com/gpu:NoSchedule`. YAML hanya diparse; belum divalidasi terhadap cluster/schema Karpenter, dan AMI alias `al2023` GPU belum dikonfirmasi terhadap dokumentasi.
- [x] **T-028** — **Diimplementasikan —** `iac/karpenter/README.md` menjelaskan trade-off biaya dan risiko reclaim spot untuk inference AI serta fallback on-demand.
- [x] **T-029** — **Diimplementasikan —** `iac/cloudflare/` mengatur record `quote-api.example.com` proxied (nilai default variabel), bypass cache `/api/*`, cache static assets, dan `import` block. Implementasi konfigurasi ada; validasi Terraform lokal tercatat di T-030.
- [x] **T-030** — **Selesai (diverifikasi lokal di toolbox) —** `scripts/50-validate-tf.sh` menjalankan `terraform fmt -check -recursive`, `init -backend=false`, dan `validate`; Terraform melaporkan `Success! The configuration is valid` dengan provider Cloudflare v5.30.0.

### Part 6 — load test, scaling, observability (opsi)

- [ ] **T-031** — **Belum — install Prometheus + Grafana dan scraping `/metrics` aplikasi.**
- [ ] **T-032** — **Belum — script k6 melalui Ingress, ramp beban, threshold dengan justifikasi dari baseline terukur.** Tidak ada script/baseline hasil pengukuran.
- [ ] **T-033** — **Belum — bukti HPA scale-out melewati 3 replica** beserta bukti placement spot/on-demand. Tidak ada capture `kubectl get hpa -w`, event, atau artifact runtime.
- [ ] **T-034** — **Belum — PrometheusRule bermakna** dan justifikasi threshold berdasar observasi beban.
- [ ] **T-035** — **Belum — dashboard Grafana 3–4 panel** (request rate, latency, replica, CPU), JSON dan screenshot yang diambil selama load test.
- [ ] **T-036** — **Belum — `LOADTEST.md`** menyebut max sustainable RPS pada mesin, bottleneck teramati, dan prioritas scale production.

## Part 7 — Ops Questions (wajib)

- [ ] **T-037** — **Belum — `OPS-ANSWERS.md` (maksimal 1,5 halaman)** menjawab: urutan upgrade EKS 1.33→1.35 termasuk control plane/addons/worker dan tiga risiko; strategi alert `KubeNodeUnreachable` saat spot reclaim tanpa kehilangan failure nyata; diagnosis langkah demi langkah LCP 5s/cache HTML Cloudflare; perbandingan dua pendekatan secrets EKS dan pilihan untuk startup multi-cluster.

## Bonus

- [ ] **T-038** — **Belum — APM-style tracing** pada endpoint quote (misalnya OpenTelemetry SDK/sidecar). Tidak ditemukan implementasi.

## Publikasi dan pekerjaan tersisa

Repo publik tersedia: https://github.com/JuniYadi/devops-tests. Image aplikasi belum terbit di GHCR, sehingga publikasi image/Golden Rule end-to-end belum terbukti. Status dan bukti CORE dirinci per butir; verifier PASS lokal tercatat pada T-013/T-014. Part 4 artifacts mencakup workflow CI, hard-fail Semgrep/Trivy gate, dan migration notes; Semgrep lokal menghasilkan 0 findings, tetapi workflow belum pernah berjalan di GitHub Actions sehingga green run dan image publication belum terbukti. Part 5 artifacts mencakup Karpenter YAML, trade-off notes, Cloudflare Terraform, dan validation script; Terraform fmt/init/validate lulus lokal di toolbox, sedangkan Karpenter hanya diparse sebagai YAML dan belum divalidasi schema/cluster (AMI alias GPU belum dikonfirmasi). Part 6 dan Part 7 masih belum dipenuhi.
