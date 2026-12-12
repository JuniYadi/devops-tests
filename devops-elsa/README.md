# DevOps take-home: implementasi lokal dan batasan

Repositori ini berisi harness k3d, API quote Bun/Hono, Helm chart, skrip publikasi/deploy/reclaim, manifest perbaikan challenge, serta IaC Cloudflare/Karpenter. Repo publik: https://github.com/JuniYadi/devops-tests. Image aplikasi belum terbit di GHCR. Workflow CI tersedia di `../.github/workflows/ci.yml`, tetapi belum pernah dijalankan di GitHub Actions; karenanya green run dan publikasi image CI belum terbukti. Terraform format/init/validate berhasil diverifikasi secara lokal di toolbox; manifest Karpenter hanya diparse sebagai YAML, bukan divalidasi terhadap schema/cluster. Karena itu Golden Rule assignment belum terbukti end-to-end.

Spesifikasi: [`../assigment/ASSIGNMENT - DevOps.md`](../assigment/ASSIGNMENT%20-%20DevOps.md).

## Quick start dan prasyarat

Perlu Docker Desktop dengan Compose, akses internet untuk image/install, Git checkout yang memiliki `origin` dan commit, serta akses GHCR untuk menerbitkan image. Host tidak perlu memasang k3d/kubectl/Helm/Terraform/k6; alat tersebut ada di toolbox. Setelah clone repo publik, masuk ke direktori proyek `devops-elsa/`, lalu jalankan:

```sh
git clone https://github.com/JuniYadi/devops-tests.git
cd devops-tests/devops-elsa
docker compose up -d
./scripts/run-all.sh
```

Perintah itu **belum end-to-end dalam checkout ini**: deployment memerlukan remote Git yang dapat diakses ArgoCD dan image aplikasi publik ber-tag SHA. `run-all.sh` menjalankan bootstrap, deploy, reclaim drill, lalu troubleshooting secara berurutan; bila prasyarat publikasi/remote tidak terpenuhi, tahap deploy gagal dan tahap sesudahnya tidak berjalan. `docker compose up -d` memulai toolbox dan bootstrap otomatis, tetapi tidak menunggu tahap deployment.

### Menyiapkan image dan metadata deploy

`git-metadata.sh` menurunkan `REPO_URL` dari `origin`, `TARGET_REVISION` dari `HEAD`, `CHART_PATH` dari direktori `chart`, dan image GHCR dari owner/repo serta SHA penuh. Deploy mengecek revision, path chart, URL dan format SHA-tagged image. Penerbitan dibutuhkan sebelum deployment:

```sh
# Dari checkout Git root devops-elsa, Docker buildx aktif dan GHCR sudah login
git remote get-url origin
git rev-parse HEAD
# Atur package name sesuai repo; nilai image harus ghcr.io/<owner>/<repo>:<full-git-sha>
QUOTE_IMAGE=ghcr.io/<owner>/<repo>:$(git rev-parse HEAD) ./scripts/15-publish-image.sh
```

`15-publish-image.sh` memakai committed tree (bukan perubahan belum commit), membangun `linux/amd64` dan `linux/arm64` dan push ke GHCR. Package harus dibuat publik agar node bisa pull; image aplikasi belum terbit dan perintah di atas menjelaskan konfigurasi, bukan klaim bahwa push atau pull sudah berhasil. Golden Rule dari clone belum terbukti end-to-end.

Jika perlu mengisi eksplisit variabel deploy di host: `REPO_URL=https://github.com/<owner>/<repo>.git TARGET_REVISION=<commit> QUOTE_IMAGE=ghcr.io/<owner>/<repo>:<sha> CHART_PATH=chart`. Jangan menaruh kredensial pada URL.

## Arsitektur: target dan kondisi implementasi

Diagram kiri menunjukkan target assignment; kanan menunjukkan implementasi file saat ini dan jalur yang bergantung pada prasyarat belum terpublikasi.

```mermaid
flowchart LR
  subgraph Target[Target assignment]
    Compose[Compose + toolbox] --> K3d[k3d cluster]
    K3d --> Pools[2 spot + 1 on-demand + 1 GPU worker]
    Pools --> Argo[ArgoCD Application]
    Argo --> Chart[Helm chart dari repo]
    Chart --> App[Quote API: 3+ replicas]
    App --> Svc[Service]
    Svc --> Ing[Traefik Ingress]
    Ing --> Host[Host :8080 /api/quote]
  end
  subgraph Current[Implementasi file; runtime belum dibuktikan]
    Compose2[Compose + toolbox] --> Cluster[k3d bootstrap + prepare labels/taint]
    Cluster --> Argo2[20-deploy.sh memasang ArgoCD/Application]
    Argo2 --> Chart2[chart: deploy, HPA, PDB, Service, Ingress]
    Chart2 --> App2[src/index.js Bun/Hono]
    App2 --> Ingress2[Traefik / host ports]
    Publish[15-publish-image.sh] -. perlu public image .-> App2
    Remote[Git remote + commit] -. perlu dapat dijangkau .-> Argo2
  end
```

Bootstrap membuat satu server dan empat agent (dua spot, satu on-demand, satu GPU melalui `troubleshoot/prepare.sh`). Chart memisahkan deployment spot-preferred dan on-demand; desain file tidak sama dengan bukti bahwa pods benar-benar berjalan. Reclaim script menghindari node spot dengan workload lain yang dapat dieviction, melakukan drain, memantau curl, kemudian mengembalikan node dengan uncordon.

## Perintah yang tersedia

Jalankan dari root proyek kecuali disebutkan:

```sh
docker compose up -d                 # toolbox dan bootstrap otomatis
./scripts/run-all.sh                 # bootstrap → deploy → reclaim → troubleshoot
./scripts/10-bootstrap.sh            # bootstrap (bisa diulang); --cleanup untuk resource milik bootstrap
./scripts/15-publish-image.sh        # host saja; build multi-arch dan push SHA image ke GHCR
./scripts/20-deploy.sh               # memasang ArgoCD dan membuat/sync Application
./scripts/25-reclaim-drill.sh        # drain spot, curl loop, reschedule, uncordon
./scripts/30-troubleshoot.sh         # apply fixed-app.yaml lalu jalankan verifier
./scripts/50-validate-tf.sh          # fmt-check, init tanpa backend, dan validate Terraform

docker compose logs toolbox
docker compose exec toolbox kubectl get nodes -L acme.io/capacity -L acme.io/node-type
docker compose exec toolbox helm version
docker compose exec toolbox terraform version
docker compose exec toolbox k6 version
```

`REPO_URL`, `TARGET_REVISION`, `QUOTE_IMAGE`, `CHART_PATH` dapat diset pada host untuk `20-deploy.sh`/`run-all.sh`; helper `git-metadata.sh` mengisi dari Git ketika tersedia. `DRILL_INGRESS_URL` mengubah URL yang digunakan reclaim drill (default internal load balancer). Port ingress default host 8080/8443; override sebelum cluster pertama dibuat dengan `INGRESS_HTTP_PORT=9080 INGRESS_HTTPS_PORT=9443 docker compose up -d`. Untuk mengganti port, bersihkan cluster dahulu karena bootstrap menolak state dengan konfigurasi port yang berbeda.

Referensi: `10-bootstrap.sh` membuat/menggunakan cluster milik bootstrap, menunggu API dan node, memasang kubeconfig, menjalankan `prepare.sh` dan menunggu Traefik. `15-publish-image.sh` membangun committed tree dan push multi-arch image. `20-deploy.sh` memasang ArgoCD, membuat Application yang menunjuk chart repo, menunggu sync dan rollout. `25-reclaim-drill.sh` menguji reclaim. `30-troubleshoot.sh` menerapkan manifest fixed dan menjalankan verifier. `50-validate-tf.sh` menjalankan pemeriksaan format dan validasi Terraform di toolbox. `run-all.sh` memanggil keempat tahap utama. `git-metadata.sh` adalah helper metadata. `troubleshoot/prepare.sh`, `verify.sh`, `broken-app.yaml`, `fixed-app.yaml`, dan `smoke-job.yaml` adalah bahan challenge (bukan script bernomor). `scripts/` dan `troubleshoot/` di-mount read-only.

`iac/` berisi konfigurasi Terraform Cloudflare (DNS proxied, cache rules, dan import record) serta rancangan Karpenter GPU di `iac/karpenter/`; Terraform tervalidasi lokal, sedangkan Karpenter baru diparse sebagai YAML. CI berada di `../.github/workflows/ci.yml` pada root repo, dengan Semgrep, Trivy, build, dan push bersyarat ke GHCR; workflow belum pernah dijalankan di GitHub Actions. `MIGRATION-NOTES.md` menjelaskan migrasi GitLab CI ke GitHub Actions serta perpindahan variables/secrets.

## Keputusan dan batasan

- k3d berjalan dari toolbox melalui Docker socket host; node cluster sibling containers. Socket memberi akses istimewa ke host—hanya gunakan di lingkungan tepercaya.
- API memakai Bun + Hono. Dockerfile aplikasi multi-stage, user non-root. Chart menyediakan probes/resources, security context, Service/Ingress, HPA minimum 3, PDB, serta affinity/spread.
- `run-all.sh` menghubungkan seluruh tahap yang ada. Repo publik tersedia di https://github.com/JuniYadi/devops-tests, tetapi image GHCR belum terbit; karena itu jalur ArgoCD dan keseluruhan Golden Rule belum terbukti berjalan. Workflow CI juga belum pernah berjalan di GitHub Actions.
- Artifact Part 4–5 tersedia dengan batasan verifikasi yang dijelaskan di atas; jangan anggap workflow CI atau Karpenter tervalidasi operasional. Part 6 dan Part 7 belum dipenuhi; lihat `TASKS.md` untuk status per requirement.

## Troubleshooting

- **Port 8080/8443 bentrok:** atur `INGRESS_HTTP_PORT`/`INGRESS_HTTPS_PORT` sebelum bootstrap baru; cleanup cluster terlebih dahulu jika state sudah ada.
- **Cluster/Traefik tertahan:** periksa `docker compose logs toolbox`, kapasitas CPU/memori/disk Docker Desktop (`docker system df`) dan akses download; jalankan ulang `./scripts/run-all.sh` setelah penyebab diatasi.
- **Ownership/name conflict:** bootstrap menolak resource bernama sama tanpa token ownership cocok. Jangan menghapus resource yang belum dipastikan milik cluster ini. Pernah ada kegagalan nyata `A container ... is not owned` ketika container tools k3d yang dibuat ulang tidak memiliki token ownership; perbaikannya adalah memberi label token pada tools image k3d dan merekreasi cluster. README/TROUBLESHOOTING.md mencatat diagnosis; jangan menerapkan penghapusan manual generik pada resource yang tidak diketahui.
- **Arsitektur:** toolbox mendukung arm64/amd64; buildx image aplikasi menargetkan keduanya. Akses registry/network tetap diperlukan.

Cleanup cluster milik bootstrap sebelum menghapus volume state:

```sh
./scripts/10-bootstrap.sh --cleanup
docker compose down -v
```

`docker compose down` saja tidak menghapus cluster k3d. Bila toolbox tidak berjalan:

```sh
docker compose down
docker compose run --rm --no-deps --entrypoint /workspace/scripts/10-bootstrap.sh toolbox --cleanup
docker compose down -v
```
