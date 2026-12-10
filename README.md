# pve-postinstall

Script post-install Proxmox VE 8 (bookworm) / 9 (trixie).

## Yang dikerjakan

1. **Repository**
   - Matikan repo enterprise (PVE + Ceph), format `.list` maupun `.sources`
   - Aktifkan `pve-no-subscription` (`/etc/apt/sources.list.d/proxmox.sources`)
   - Opsional: ganti mirror Debian (`--mirror`)
2. **apt update + full-upgrade** (non-interaktif, config lama dipertahankan)
3. **Matikan swap**: `swapoff -a` + baris swap di `/etc/fstab` dikomentari
4. **LVM**: hapus storage `local-lvm` + LV `pve/data` & `pve/swap`,
   lalu `pve/root` diperbesar ke 100% sisa VG (filesystem ikut di-resize, ext4/xfs).
   Storage `local` otomatis diberi content `images` + `rootdir` supaya bisa menyimpan disk VM/CT.

File yang diubah di-backup ke `/root/pve-postinstall-backup-<tanggal>/`.

## Perintah untuk Proxmox baru

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/fahry2708/start-proxmox-first/main/pve-postinstall.sh) --mirror http://mr.heru.id
```

Opsi mirror Debian (pilih salah satu):

| Mirror | Opsi |
|---|---|
| mr.heru.id | `--mirror http://mr.heru.id` |
| mirror.sg.gs | `--mirror http://mirror.sg.gs` |

Contoh pakai mirror.sg.gs:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/fahry2708/start-proxmox-first/main/pve-postinstall.sh) --mirror http://mirror.sg.gs
```

Tambahkan `--dry-run` di akhir untuk melihat rencana tanpa mengubah apa pun.
Tanpa `--mirror`, mirror Debian yang sudah ada tidak diubah.

## Pemakaian (clone repo)

```bash
bash pve-postinstall.sh --dry-run                    # lihat rencana dulu
bash pve-postinstall.sh                              # jalankan (konfirmasi sebelum hapus LVM)
bash pve-postinstall.sh --mirror http://mr.heru.id   # + ganti mirror Debian
bash pve-postinstall.sh --no-lvm                     # tanpa hapus local-lvm
bash pve-postinstall.sh --yes                        # tanpa konfirmasi
```

Opsi lain: `--no-repo`, `--no-upgrade`, `--no-swap`.

## Pengaman

- Langkah LVM **dibatalkan** kalau masih ada disk VM/CT di thin pool `pve/data`
- Konfirmasi ketik `ya` sebelum menghapus LVM (kecuali `--yes`)
- Kalau `pve/root` tidak ada (install ZFS/btrfs), langkah LVM dilewati
- Kalau sudah pernah dijalankan (local-lvm sudah tidak ada), tidak ada yang diubah

> ⚠️ Menghapus `local-lvm` menghapus **semua data** di storage itu. Jalankan di server baru.
> Setelah ini disk VM/CT disimpan di storage `local` (`/var/lib/vz`).
