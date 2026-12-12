# Catatan Migrasi CI: GitLab CI → GitHub Actions

Workflow baru: `.github/workflows/ci.yml` (di root repo). Yang dimigrasikan adalah **maksud** pipeline lama, bukan filenya.

## Alur pipeline baru

1. `semgrep` (SAST): `semgrep scan --config p/default --config p/javascript --error devops-elsa/src`. Ada temuan berarti exit code 1 dan pipeline gagal. Tidak ada `continue-on-error`.
2. `build-push` (`needs: semgrep`, jadi hanya jalan jika scan lulus):
   - Build image amd64 lokal, lalu **Trivy** gating `HIGH,CRITICAL` (`exit-code: 1`, `ignore-unfixed: true`).
   - Login ke GHCR memakai `GITHUB_TOKEN` (hanya pada push ke `main`).
   - Build multi-arch `linux/amd64,linux/arm64` dan push **hanya pada push ke `main`**. Pada PR image hanya dibuild, tidak dipush.
   - Tag: `ghcr.io/juniyadi/devops-tests:<git-sha-lengkap>` (nama sama dengan yang diturunkan `scripts/git-metadata.sh`), plus `latest` sebagai tag kemudahan saja. Chart/ArgoCD memakai tag SHA.
3. Tidak ada job deploy. Deploy memakai GitOps: ArgoCD memantau chart di repo ini dan merekonsiliasi cluster. CI tidak pernah menjalankan `kubectl` atau memegang kubeconfig.

## Tabel perubahan legacy → baru

| Legacy (GitLab) | Baru (GitHub Actions) | Alasan |
|---|---|---|
| `sonar_check` dengan `allow_failure: true` | Semgrep dengan `--error`, tanpa `continue-on-error`, dan menjadi prasyarat build (`needs`) | Scan yang tidak bisa gagal hanyalah dekorasi. Sekarang temuan memblokir merge dan build. |
| `npm test \|\| echo "tests flaky, continuing"` | Langkah dihapus, tidak diganti test palsu | `\|\|  echo` membuat test selalu hijau. API ini belum punya unit test, jadi langkah test palsu hanya menipu. Test nyata ditambahkan nanti, dan harus gagal bila merah. |
| Tag `latest` saja | Tag git SHA lengkap (+ `latest` hanya kenyamanan) | `latest` mutable: tidak bisa direproduksi, tidak bisa di-rollback, dan tidak bisa dikaitkan ke commit. SHA bersifat immutable. |
| `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` di `variables:` pada file | Tidak ada kredensial di repo. Registry memakai `GITHUB_TOKEN` berumur pendek. Akses cloud, bila perlu, lewat OIDC | Kredensial di repo bocor lewat riwayat git, dan static key tidak pernah kedaluwarsa. Meski nilainya contoh, polanya salah. |
| `node:16`, `docker:20.10` + dind, `bitnami/kubectl:1.24` | Runner `ubuntu-latest`, Docker Buildx, action dengan versi mayor dipatok. Image runtime Bun dipatok digest | Semua versi lama sudah EOL dan tidak menerima patch keamanan. dind membutuhkan mode privileged. |
| `only: master` | Trigger `push` ke `main` + `pull_request` | Scan dan build harus berjalan pada PR sebelum merge. Image hanya dipush dari `main`. |
| `deploy_prod`: `kubectl set image ... :latest` imperatif, manual | GitOps via ArgoCD. CI hanya menghasilkan image bertag SHA | Deploy imperatif menimbulkan drift dan tidak ada jejak di Git. Dengan GitOps, perubahan tercatat di Git, bisa di-review, dan bisa di-rollback. CI tidak butuh akses cluster. |
| `KUBECONFIG_CONTENT` ditulis ke `/tmp/kubeconfig` | Dihapus | Kredensial cluster berumur panjang di runner CI adalah risiko. ArgoCD menarik dari dalam cluster, jadi tidak perlu kubeconfig di CI. |
| Izin implisit | `permissions: {}` global, lalu per job: `semgrep` = `contents: read`, `build-push` = `contents: read` + `packages: write` | Prinsip least privilege untuk `GITHUB_TOKEN`. |

## Migrasi variables/secrets GitLab untuk proyek nyata

| GitLab | GitHub | Catatan |
|---|---|---|
| CI/CD variable biasa (non-sensitif, mis. `AWS_DEFAULT_REGION`) | **Actions variables** (`vars.*`) di level repo/org/environment | Dapat dibaca terbuka. |
| Variable *masked* (mis. `SONAR_TOKEN`) | **Actions secrets** (`secrets.*`) | Secret otomatis disamarkan di log. Dibuat lewat UI atau `gh secret set`, tidak pernah ditulis di YAML. |
| Variable *protected* (hanya branch/tag protected) | **Environment secrets** pada environment (mis. `production`) dengan *deployment branches* dibatasi ke `main` | Secret hanya tersedia bagi job yang memakai `environment:` itu. |
| `when: manual` + approval | **Environments dengan required reviewers** | Persetujuan manusia dicatat oleh GitHub sebelum job yang memakai secret environment berjalan. |
| Static key AWS/GCP | **OIDC** ke cloud: job memakai `permissions: id-token: write` dan `aws-actions/configure-aws-credentials` dengan `role-to-assume` | Token berumur pendek per run. Trust policy IAM dibatasi ke repo/branch/environment tertentu. Tidak ada key yang disimpan. |
| `CI_REGISTRY_USER`/`CI_REGISTRY_PASSWORD` | `GITHUB_TOKEN` (+ `packages: write`) | Tidak perlu secret tambahan. |
| `KUBECONFIG_CONTENT` | Tidak dimigrasikan | Diganti GitOps (ArgoCD). |
| `SONAR_HOST_URL`, `SONAR_TOKEN` | Tidak dimigrasikan | Diganti Semgrep dengan ruleset publik, tanpa token. Jika kembali ke Sonar, simpan sebagai secrets. |

Langkah praktis: inventarisasi variable lama, lalu klasifikasikan (publik / rahasia / per-environment). **Rotasi** semua kredensial yang pernah ada di riwayat git. Buat environment `production` dengan reviewer, pindahkan secret yang perlu, lalu hapus variable lama di GitLab.

## Catatan jujur

- **Belum ada bukti run hijau.** Workflow ini sudah ditulis dan divalidasi sintaksnya (parse YAML), tetapi belum pernah dijalankan. Run hijau baru terbukti setelah push, dan bukti itu ada di tab Actions repo.
- **Risiko run pertama:** Semgrep `p/default`/`p/javascript` bisa menandai kode di `src`, dan Trivy bisa menemukan CVE HIGH/CRITICAL pada base image. Keduanya sengaja memblokir. Perbaikannya adalah memperbaiki kode atau menaikkan base image, bukan melonggarkan gate.
- **Trivy hanya memindai varian `linux/amd64`.** Varian arm64 dibuild dari Dockerfile dan base image yang sama, tetapi tidak dipindai terpisah.
- **Tidak ada unit test** di API, jadi tidak ada langkah test. Itu keputusan sadar, bukan kelalaian.
- **Cosign (bonus) tidak dikerjakan** demi menjaga cakupan tetap kecil.
