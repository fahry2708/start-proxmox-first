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
   lalu `pve/root` diperbesar ke 100% sisa VG (filesystem ikut di-resize, ext4/xfs)

File yang diubah di-backup ke `/root/pve-postinstall-backup-<tanggal>/`.

## Pemakaian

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
> Setelah ini disk VM disimpan di storage `local` (`/var/lib/vz`); tambahkan content `images`
> di storage `local` (Datacenter > Storage) atau pakai `create-templates.sh` dari repo template-pve-auto.
