# AI usage disclosure

AI digunakan sebagai assistant untuk membantu pekerjaan pada harness/bootstrap, API dan deployment, troubleshooting, serta dokumentasi. Dalam konteks pengerjaan ini, model berperan sebagai **assistant AI**; saya tidak mengklaim telah menggunakan Copilot, Claude, Cursor, atau produk AI lain karena tidak ada bukti penggunaan alat-alat tersebut dalam catatan yang tersedia.

## Prompt representatif

Berikut prompt pengguna yang benar-benar menjadi arahan kerja:

1. “ok kerjakan core dulu satu-satu, terus aku ingat ada tasks buat API Backend, buat aja pakai BUN + Hono , biar gampang karena formatnya mirip expressjs” — mengarahkan implementasi CORE bertahap dan API menggunakan Bun + Hono.
2. “ok gpp, delete cluster nya dan ikuti step requirmentnya” — meminta cluster dihapus dan alur dikerjakan mengikuti spesifikasi.
3. “TASKS kasi id juga dong biar gampang track nya” — meminta checklist task memiliki ID stabil untuk pelacakan.

## Contoh keluaran AI yang salah dan verifikasi

Bootstrap pernah gagal dengan pesan `A container ... is not owned`: k3d membuat ulang container tools, tetapi container itu tidak membawa token ownership yang dipakai bootstrap untuk membuktikan resource miliknya. Penjelasan/implementasi awal AI yang menganggap resource tools tersebut sudah memiliki token tidak sesuai dengan perilaku yang teramati. Kegagalan terlihat pada eksekusi `run-all.sh`; penanganannya adalah mengubah image tools k3d agar container hasil recreate membawa label token ownership, lalu merekreasi cluster. Setelah perubahan itu, `run-all.sh` berhasil dua kali menurut catatan troubleshooting pengerjaan. Ini adalah hasil yang dilaporkan dari eksekusi terdahulu, bukan klaim bahwa runtime telah diuji ulang untuk disclosure ini.

Saya memperlakukan keluaran AI sebagai saran yang perlu dibandingkan dengan spesifikasi, source, skrip, dan perilaku yang diamati. Dokumentasi ini tidak mengklaim keberhasilan yang tidak didukung bukti runtime.
