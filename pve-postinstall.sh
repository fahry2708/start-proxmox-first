#!/usr/bin/env bash
# Post-install Proxmox VE (8/bookworm & 9/trixie)
#
#   1. Repo: matikan enterprise (PVE + Ceph), aktifkan pve-no-subscription,
#      set mirror Debian (opsional)
#   2. apt update + full-upgrade
#   3. Matikan swap (swapoff + nonaktifkan di /etc/fstab)
#   4. Hapus storage local-lvm + LV pve/data & pve/swap,
#      lalu perbesar pve/root ke 100% sisa VG (resize filesystem otomatis),
#      storage "local" diberi content images + rootdir untuk disk VM/CT
#
# Pemakaian (sebagai root di host Proxmox):
#   bash pve-postinstall.sh                     # interaktif, konfirmasi sebelum hapus LVM
#   bash pve-postinstall.sh --mirror http://mr.heru.id
#   bash pve-postinstall.sh --no-lvm            # hanya repo + upgrade + swap
#   bash pve-postinstall.sh --yes               # tanpa konfirmasi (hati-hati)
#   bash pve-postinstall.sh --dry-run           # tampilkan rencana saja
#
# Backup file yang diubah disimpan di /root/pve-postinstall-backup-<tanggal>/

set -euo pipefail

# ===== Default =====
DEBIAN_MIRROR=""        # kosong = tidak mengubah debian.sources; contoh: http://deb.debian.org
DO_REPO=1
DO_UPGRADE=1
DO_SWAP=1
DO_LVM=1
ASSUME_YES=0
DRY_RUN=0
VG=pve
# ===================

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [ $# -gt 0 ]; do
  case "$1" in
    --mirror)     DEBIAN_MIRROR=${2%/}; shift ;;
    --no-repo)    DO_REPO=0 ;;
    --no-upgrade) DO_UPGRADE=0 ;;
    --no-swap)    DO_SWAP=0 ;;
    --no-lvm)     DO_LVM=0 ;;
    -y|--yes)     ASSUME_YES=1 ;;
    --dry-run)    DRY_RUN=1 ;;
    -h|--help)    usage ;;
    *) echo "Opsi tidak dikenal: $1"; usage ;;
  esac
  shift
done

log()  { echo -e "\e[1;32m==>\e[0m $*"; }
warn() { echo -e "\e[1;33m[!]\e[0m $*"; }
die()  { echo -e "\e[1;31m[x]\e[0m $*" >&2; exit 1; }
run()  { if [ "$DRY_RUN" = 1 ]; then echo "    [dry-run] $*"; else "$@"; fi; }
confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  [ "$DRY_RUN" = 1 ] && return 0
  read -r -p "$1 Ketik 'ya' untuk lanjut: " ans
  [ "$ans" = "ya" ]
}

[ "$(id -u)" -eq 0 ] || die "Harus dijalankan sebagai root"
command -v pveversion >/dev/null || die "Bukan host Proxmox (pveversion tidak ada)"

. /etc/os-release
CODENAME=${VERSION_CODENAME:-}
case "$CODENAME" in
  bookworm|trixie) ;;
  *) die "Versi Debian '$CODENAME' tidak didukung (hanya bookworm/trixie)" ;;
esac
log "$(pveversion) | Debian $CODENAME"

BACKUP=/root/pve-postinstall-backup-$(date +%Y%m%d-%H%M%S)
backup() {
  for f in "$@"; do
    [ -e "$f" ] || continue
    run mkdir -p "$BACKUP$(dirname "$f")"
    run cp -a "$f" "$BACKUP$f"
  done
}
write_file() {  # write_file <path>  (isi dari stdin)
  local content; content=$(cat)
  if [ "$DRY_RUN" = 1 ]; then
    echo "    [dry-run] tulis $1:"; sed 's/^/        /' <<<"$content"
  else
    printf '%s\n' "$content" > "$1"
  fi
}

SRC=/etc/apt/sources.list.d

# ---------- 1. Repository ----------
if [ "$DO_REPO" = 1 ]; then
  log "Repository"
  backup /etc/apt/sources.list "$SRC"/*.list "$SRC"/*.sources

  # Matikan semua repo enterprise (format .list dan .sources)
  for f in "$SRC"/*.list /etc/apt/sources.list; do
    [ -f "$f" ] || continue
    if grep -qE '^[^#].*enterprise\.proxmox\.com' "$f"; then
      echo "    komentari enterprise di $f"
      run sed -i -E 's|^([^#].*enterprise\.proxmox\.com.*)|# \1|' "$f"
    fi
  done
  for f in "$SRC"/*.sources; do
    [ -f "$f" ] || continue
    if grep -qE '^URIs:.*enterprise\.proxmox\.com' "$f" && ! grep -qiE '^Enabled:[[:space:]]*(no|false)' "$f"; then
      echo "    nonaktifkan $f (Enabled: false)"
      run sed -i -e '/^Enabled:/d' -e '/^Types:/a Enabled: false' "$f"
    fi
  done

  # Hapus definisi no-subscription lama (hindari duplikat), lalu tulis ulang dalam format deb822
  for f in "$SRC"/*.list; do
    [ -f "$f" ] || continue
    if grep -qE '^[^#].*download\.proxmox\.com/debian/pve.*pve-no-subscription' "$f"; then
      echo "    hapus $f (diganti proxmox.sources)"
      run rm -f "$f"
    fi
  done
  write_file "$SRC/proxmox.sources" <<EOF
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: $CODENAME
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

  # Mirror Debian (opsional)
  if [ -n "$DEBIAN_MIRROR" ]; then
    echo "    mirror Debian -> $DEBIAN_MIRROR"
    run rm -f /etc/apt/sources.list
    write_file "$SRC/debian.sources" <<EOF
Types: deb
URIs: $DEBIAN_MIRROR/debian/
Suites: $CODENAME $CODENAME-updates
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: $DEBIAN_MIRROR/debian-security/
Suites: $CODENAME-security
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
  fi
fi

# ---------- 2. Update & upgrade ----------
if [ "$DO_UPGRADE" = 1 ]; then
  log "apt update + full-upgrade"
  run apt-get update
  run env DEBIAN_FRONTEND=noninteractive apt-get -y \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade
fi

# ---------- 3. Swap ----------
if [ "$DO_SWAP" = 1 ]; then
  log "Matikan swap"
  run swapoff -a
  if grep -qE '^[^#].*[[:space:]]swap[[:space:]]' /etc/fstab; then
    backup /etc/fstab
    echo "    komentari baris swap di /etc/fstab"
    run sed -i -E 's|^([^#].*[[:space:]]swap[[:space:]].*)|# \1|' /etc/fstab
  fi
  run systemctl daemon-reload
fi

# ---------- 4. LVM: hapus local-lvm, perbesar root ----------
if [ "$DO_LVM" = 1 ]; then
  log "LVM: hapus local-lvm (pve/data) & pve/swap, perbesar pve/root"

  if ! lvs "$VG/root" >/dev/null 2>&1; then
    warn "LV $VG/root tidak ada (mungkin install ZFS/btrfs), langkah LVM dilewati"
  else
    has_data=0; lvs "$VG/data" >/dev/null 2>&1 && has_data=1
    has_swap=0; lvs "$VG/swap" >/dev/null 2>&1 && has_swap=1

    if [ "$has_data" = 1 ]; then
      # Pastikan tidak ada disk VM/CT di pve/data
      inuse=$(lvs --noheadings -o lv_name,pool_lv "$VG" | awk '$2=="data"{print $1}')
      if [ -n "$inuse" ]; then
        die "Masih ada volume di thin pool $VG/data, batal:\n$inuse"
      fi
    fi
    # Swap LV dihapus -> pastikan tidak aktif & tidak dipanggil di fstab (hindari boot lambat)
    if [ "$has_swap" = 1 ]; then
      run swapoff "/dev/$VG/swap" 2>/dev/null || true
      if grep -qE "^[^#]*/dev/(mapper/$VG-swap|$VG/swap)" /etc/fstab; then
        backup /etc/fstab
        echo "    komentari $VG/swap di /etc/fstab"
        run sed -i -E "s@^([^#]*/dev/(mapper/$VG-swap|$VG/swap).*)@# \\1@" /etc/fstab
      fi
    fi

    lvs "$VG"
    if [ "$has_data" = 0 ] && [ "$has_swap" = 0 ] && [ "$(vgs --noheadings -o vg_free --units b "$VG" | tr -dc 0-9)" = 0 ]; then
      log "local-lvm/swap sudah tidak ada dan VG penuh dipakai root, tidak ada yang diubah"
    elif confirm "LV $VG/data (local-lvm) dan $VG/swap akan DIHAPUS permanen."; then
      if grep -qE '^lvmthin: local-lvm' /etc/pve/storage.cfg; then
        backup /etc/pve/storage.cfg
        run pvesm remove local-lvm
      fi
      [ "$has_data" = 1 ] && run lvremove -y "$VG/data"
      [ "$has_swap" = 1 ] && run lvremove -y "$VG/swap"

      # lvextend -r = sekalian resize filesystem (ext4/xfs)
      if [ "$DRY_RUN" = 1 ] || [ "$(vgs --noheadings -o vg_free --units b "$VG" | tr -dc 0-9)" != 0 ]; then
        run lvextend -r -l +100%FREE "$VG/root"
      else
        warn "Tidak ada ruang kosong di VG $VG"
      fi
      run systemctl daemon-reload

      # local-lvm hilang -> storage "local" dipakai untuk disk VM & CT
      lc=$(awk '$1 ~ /:$/ {cur=$2} cur=="local" && $1=="content" {print $2}' /etc/pve/storage.cfg)
      add=""
      for c in images rootdir; do [[ ",$lc," == *",$c,"* ]] || add="$add,$c"; done
      if [ -n "$add" ]; then
        echo "    tambah content${add//,/ } ke storage local"
        run pvesm set local --content "${lc}${add}"
      fi
    else
      warn "Langkah LVM dibatalkan"
    fi
  fi
fi

# ---------- Ringkasan ----------
log "Selesai"
[ -d "$BACKUP" ] && echo "Backup: $BACKUP"
lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS -e 7,11,43
df -h /
[ "$DO_UPGRADE" = 1 ] && [ -f /var/run/reboot-required ] && warn "Reboot disarankan (ada update kernel)"
exit 0
