#!/usr/bin/env bash
# ==============================================================================
# Arch Linux — Alienware (Core 7 240H / RTX 3050 / 32 GB / NVMe 1 TB)
# UEFI + systemd-boot + BTRFS (@, @home) + Timeshift + Zram 4 GiB
# Noctalia V5 + Umbriel + Noctalia Greeter (greetd) + Luciole
#
# Rodar como root dentro do ISO Live do Arch Linux, com internet ativa.
# Todos os pacotes vêm dos repositórios oficiais (core/extra/multilib): sem AUR.
# ==============================================================================
set -euo pipefail

readonly DISK="/dev/nvme0n1"
readonly ESP="${DISK}p1"
readonly ROOT="${DISK}p2"
readonly HOSTNAME="Alienware"
readonly TIMEZONE="America/Sao_Paulo"
readonly LOCALE="pt_BR.UTF-8"
readonly KEYMAP="br-abnt2"
readonly ADMIN_USER="wlubke"
readonly STANDARD_USER="olubke"
readonly ZRAM_MIB="4096"

info() { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
die()  { printf '\n\033[1;31m[ERRO]\033[0m %s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------------------
# Pré-verificações
# ------------------------------------------------------------------------------
[[ $(id -u) -eq 0 ]] || die "Execute como root no ISO Live do Arch."
[[ -d /sys/firmware/efi ]] || die "Este script exige inicialização UEFI."
[[ -b "$DISK" ]] || die "Disco $DISK não encontrado. Ajuste DISK no topo do script."

if ! curl -fsSI https://archlinux.org >/dev/null 2>&1; then
    die "Sem internet. Conecte-se primeiro (ex.: 'iwctl' ou 'nmcli dev wifi connect <SSID>') e rode o script novamente."
fi

timedatectl set-ntp true
loadkeys "$KEYMAP"

info "Disco de destino:"
lsblk -d -o NAME,SIZE,MODEL,TYPE "$DISK"
printf '\n\033[1;31mATENÇÃO: %s será APAGADO COMPLETAMENTE (sem dual-boot).\033[0m\n' "$DISK"
read -rp "Digite FORMAT para confirmar: " CONFIRM </dev/tty
[[ "$CONFIRM" == "FORMAT" ]] || die "Abortado pelo usuário."

read -rsp "Senha para $ADMIN_USER (administrador / sudo): " PASS_ADMIN </dev/tty; echo
[[ -n "$PASS_ADMIN" ]] || die "Senha de $ADMIN_USER não pode ser vazia."
read -rsp "Senha para $STANDARD_USER (usuário padrão, sem sudo): " PASS_STD </dev/tty; echo
[[ -n "$PASS_STD" ]] || die "Senha de $STANDARD_USER não pode ser vazia."

# ------------------------------------------------------------------------------
# Espelhos e habilitação do [multilib] (necessário para Steam e lib32-*)
# ------------------------------------------------------------------------------
info "Selecionando espelhos rápidos no Brasil..."
if command -v reflector >/dev/null 2>&1; then
    reflector --country Brazil --protocol https --latest 5 --sort rate --save /etc/pacman.d/mirrorlist || true
fi

info "Habilitando [multilib]..."
sed -i '/^#\[multilib\]/,+1 s/^#//' /etc/pacman.conf
grep -q '^\[multilib\]' /etc/pacman.conf || die "Falha ao habilitar [multilib] em /etc/pacman.conf."
pacman -Sy

# ------------------------------------------------------------------------------
# Particionamento GPT: ESP 2 GiB (FAT32) + BTRFS (restante)
# systemd-boot só lê FAT: kernel, initramfs e loader/entries/*.conf ficam na ESP (/boot)
# ------------------------------------------------------------------------------
info "Apagando tabela de partições e criando ESP + BTRFS..."
wipefs -af "$DISK"
sgdisk --zap-all "$DISK"
sgdisk -n1:1M:+2G -t1:ef00 -c1:"ESP" "$DISK"
sgdisk -n2:0:0     -t2:8300 -c2:"ArchBtrfs" "$DISK"
udevadm settle
sleep 1

mkfs.vfat -F32 -n ESP "$ESP"
mkfs.btrfs -f -L ArchBtrfs "$ROOT"

BTRFS_OPTS="noatime,compress=zstd:1,space_cache=v2,ssd"

info "Criando subvolumes compatíveis com Timeshift (@ e @home)..."
mount -o "$BTRFS_OPTS" "$ROOT" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
# Evita subvolumes aninhados dentro de @ (o Timeshift não lida bem com eles)
mkdir -p /mnt/@/var/lib/machines /mnt/@/var/lib/portables
umount /mnt

mount -o "subvol=@,$BTRFS_OPTS" "$ROOT" /mnt
mkdir -p /mnt/home /mnt/boot
mount -o "subvol=@home,$BTRFS_OPTS" "$ROOT" /mnt/home
mount "$ESP" /mnt/boot

ROOT_UUID="$(blkid -s UUID -o value "$ROOT")"
readonly ROOT_UUID

info "Instalando base + Noctalia V5 / Umbriel / Greeter / Luciole + NVIDIA + jogos..."
pacstrap -K /mnt \
  base base-devel linux linux-lts linux-headers linux-lts-headers linux-firmware intel-ucode \
  sudo nano git curl wget unzip rsync btop man-db pacman-contrib \
  efibootmgr \
  btrfs-progs timeshift cronie zram-generator \
  networkmanager bluez bluez-utils \
  nvidia-open-dkms nvidia-utils lib32-nvidia-utils nvidia-prime libva-nvidia-driver egl-gbm \
  mesa lib32-mesa vulkan-icd-loader lib32-vulkan-icd-loader \
  noctalia umbriel luciole noctalia-greeter greetd xdg-desktop-portal-umbriel \
  polkit accountsservice xorg-xwayland xorg-xhost \
  pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber gst-plugin-pipewire \
  sound-theme-freedesktop noto-fonts noto-fonts-emoji brightnessctl power-profiles-daemon \
  firefox kitty steam mangohud lib32-mangohud gamemode lib32-gamemode

genfstab -U /mnt >> /mnt/etc/fstab

# ------------------------------------------------------------------------------
# Configuração dentro do sistema instalado
# ------------------------------------------------------------------------------
info "Configurando sistema (locale, usuários, systemd-boot, Zram, Timeshift, greetd)..."

arch-chroot /mnt \
  env ROOT_UUID="$ROOT_UUID" DISK="$DISK" \
      HOSTNAME="$HOSTNAME" TIMEZONE="$TIMEZONE" LOCALE="$LOCALE" KEYMAP="$KEYMAP" \
      ADMIN_USER="$ADMIN_USER" STANDARD_USER="$STANDARD_USER" \
      PASS_ADMIN="$PASS_ADMIN" PASS_STD="$PASS_STD" ZRAM_MIB="$ZRAM_MIB" \
  bash -s <<'CHROOT'
set -euo pipefail

# --- Console, fuso horário, locale, hostname ---------------------------------
loadkeys "$KEYMAP"
echo "$KEYMAP" > /etc/vconsole.conf

ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

sed -i "s/^#\(${LOCALE} UTF-8\)/\1/" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "$LOCALE" > /etc/locale.conf

printf '%s\n' "$HOSTNAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOSTNAME}.localdomain ${HOSTNAME}
EOF

# --- Usuários: root bloqueado, wlubke admin (wheel), olubke padrão ------------
useradd -m -G wheel -s /bin/bash "$ADMIN_USER"
printf '%s:%s\n' "$ADMIN_USER" "$PASS_ADMIN" | chpasswd

useradd -m -s /bin/bash "$STANDARD_USER"
printf '%s:%s\n' "$STANDARD_USER" "$PASS_STD" | chpasswd

passwd -l root

mkdir -p /etc/sudoers.d
cat > /etc/sudoers.d/99-wheel <<'EOF'
%wheel ALL=(ALL:ALL) ALL
EOF
chmod 440 /etc/sudoers.d/99-wheel

# --- Pacman: downloads paralelos ---------------------------------------------
sed -i 's/^#ParallelDownloads = 5/ParallelDownloads = 5/' /etc/pacman.conf

# --- mkinitcpio: btrfs + vfat (protege contra emergency mode ao restaurar
#     snapshot do Timeshift) + nvidia carregado cedo para Wayland ---------------
cat > /etc/mkinitcpio.conf <<'EOF'
MODULES=(btrfs vfat nvidia)
BINARIES=(/usr/bin/btrfs)
FILES=()
HOOKS=(base udev autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck)
COMPRESSION="zstd"
EOF

# --- Compila os módulos NVIDIA (open kernel modules) para AMBOS os kernels ----
for KVER in $(find /usr/lib/modules -maxdepth 1 -mindepth 1 -type d -printf '%f\n'); do
    echo "==> Compilando módulos DKMS para ${KVER}..."
    dkms autoinstall -k "$KVER"
done

mkinitcpio -P

# --- systemd-boot (UEFI) ------------------------------------------------------
# --no-variables porque o arch-chroot normal não altera variáveis EFI;
# a entrada NVRAM é registrada abaixo via efibootmgr (acesso direto ao efivarfs).
bootctl --no-variables install
mkdir -p /boot/loader/entries

cat > /boot/loader/loader.conf <<'EOF'
default   arch.conf
timeout   5
console-mode max
editor    yes
EOF

cat > /boot/loader/entries/arch.conf <<EOF
title   Arch Linux
linux   /vmlinuz-linux
initrd  /intel-ucode.img
initrd  /initramfs-linux.img
options root=UUID=${ROOT_UUID} rw rootflags=subvol=@ nvidia_drm.modeset=1 nvidia_drm.fbdev=1
EOF

cat > /boot/loader/entries/arch-lts.conf <<EOF
title   Arch Linux (LTS)
linux   /vmlinuz-linux-lts
initrd  /intel-ucode.img
initrd  /initramfs-linux-lts.img
options root=UUID=${ROOT_UUID} rw rootflags=subvol=@ nvidia_drm.modeset=1 nvidia_drm.fbdev=1
EOF

cat > /boot/loader/entries/arch-fallback.conf <<EOF
title   Arch Linux (fallback initramfs)
linux   /vmlinuz-linux
initrd  /intel-ucode.img
initrd  /initramfs-linux-fallback.img
options root=UUID=${ROOT_UUID} rw rootflags=subvol=@ nvidia_drm.modeset=1 nvidia_drm.fbdev=1
EOF

if ! efibootmgr | grep -qi "Linux Boot Manager"; then
    efibootmgr --create --disk "$DISK" --part 1 \
      --label "Linux Boot Manager" \
      --loader '\EFI\systemd\systemd-bootx64.efi' --unicode
fi

bootctl

# --- Zram 4 GiB (sem swap em disco) ------------------------------------------
cat > /etc/systemd/zram-generator.conf <<EOF
[zram0]
zram-size = ${ZRAM_MIB}
compression-algorithm = zstd
EOF

# --- Timeshift (modo BTRFS, @ e @home) ----------------------------------------
mkdir -p /etc/timeshift
cat > /etc/timeshift/timeshift.json <<EOF
{
    "backup_device_uuid": "${ROOT_UUID}",
    "do_first_run": "false",
    "btrfs_mode": "true",
    "include_btrfs_home_for_backup": "true",
    "include_btrfs_home_for_restore": "false",
    "schedule_daily": "true",
    "count_daily": "7",
    "schedule_weekly": "true",
    "count_weekly": "4",
    "schedule_monthly": "true",
    "count_monthly": "6",
    "date_format": "%Y-%m-%d %H:%M:%S",
    "exclude": [],
    "exclude-apps": []
}
EOF

# --- Noctalia Greeter + greetd -------------------------------------------------
id -u greeter >/dev/null 2>&1 || \
    useradd --system -M -d /var/lib/noctalia-greeter -s /usr/bin/nologin -U greeter
systemd-tmpfiles --create noctalia-greeter.conf

cat > /etc/greetd/config.toml <<'EOF'
[terminal]
vt = 1

[default_session]
command = "/usr/bin/noctalia-greeter-session"
user = "greeter"
EOF

noctalia-greeter-apply-appearance --setup-system || \
    echo "Aviso: não foi possível inicializar o estado do greeter no chroot; será criado no primeiro boot."
noctalia-greeter passwordless-sync enable "$ADMIN_USER" || true

# --- Configuração mínima do Umbriel para cada usuário (sem dotfiles pessoais) -
# Copia o config.toml oficial e apenas habilita o autostart do Noctalia.
configure_user() {
    local u="$1" home
    home="$(getent passwd "$u" | cut -d: -f6)"
    install -d -o "$u" -g "$u" -m 755 "$home/.config"
    install -d -o "$u" -g "$u" -m 755 "$home/.config/umbriel"
    install -o "$u" -g "$u" -m 644 /usr/share/umbriel/config.toml "$home/.config/umbriel/config.toml"
    sed -i 's/^# autostart = \["noctalia", "kitty"\]/autostart = ["noctalia"]/' \
        "$home/.config/umbriel/config.toml"
    chown -R "$u:$u" "$home/.config" "$home/.cache" "$home/.local" 2>/dev/null || true
    su -s /bin/sh "$u" -c 'xdg-user-dirs-update' || true
}
configure_user "$ADMIN_USER"
configure_user "$STANDARD_USER"

# --- Serviços -----------------------------------------------------------------
# --- Serviços -----------------------------------------------------------------
systemctl enable NetworkManager.service bluetooth.service cronie.service \
                fstrim.timer accounts-daemon.service greetd.service \
                systemd-timesyncd.service systemd-boot-update.service paccache.timer

echo "==> Configuração interna concluída."
CHROOT

# ------------------------------------------------------------------------------
# Finalização
# ------------------------------------------------------------------------------
umount -R /mnt

info "Instalação concluída! Retire o meio de boot do ISO e reinicie."
printf '  Login administrativo : %s (grupo wheel, sudo com senha; root bloqueado)\n' "$ADMIN_USER"
printf '  Login padrão         : %s (sem acesso root)\n' "$STANDARD_USER"
printf '  Hostname             : %s\n' "$HOSTNAME"
printf '  Snapshots            : sudo timeshift --create --comments "Instalação limpa"\n'
printf '  Jogos na RTX 3050    : Steam → Opções de lançamento → prime-run gamemoderun %%command%%\n'
read -rp "Pressione Enter para reiniciar agora (ou Ctrl+C para cancelar)... " _
reboot
