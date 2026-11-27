#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# БАЗОВЫЙ СКРИПТ УСТАНОВКИ ARCH LINUX (1-й SSD -> / | 2-й SSD -> /home)
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  УСТАНОВКА ARCH LINUX (1-й SSD: Система / | 2-й SSD: /home)          ${NC}"
echo -e "${CYAN}======================================================================${NC}"

if [[ ! -d /sys/firmware/efi/efivars ]]; then
    echo -e "${RED}Ошибка: Система загружена не в режиме UEFI!${NC}"
    exit 1
fi

timedatectl set-ntp true

echo -e "\n${YELLOW}Доступные диски в системе:${NC}"
lsblk -d -p -n -l -o NAME,SIZE,MODEL | grep -v "loop"

echo ""
read -rp "1) Введите имя СИСТЕМНОГО диска (112 ГБ, например /dev/sda): " SYS_DISK
read -rp "2) Введите имя ДИСКА ПОД /home (447 ГБ, например /dev/sdb): " HOME_DISK

if [[ ! -b "$SYS_DISK" || ! -b "$HOME_DISK" ]]; then
    echo -e "${RED}Ошибка: Один из указанных дисков не найден!${NC}"
    exit 1
fi

if [[ "$SYS_DISK" == "$HOME_DISK" ]]; then
    echo -e "${RED}Ошибка: Вы указали один и тот же диск дважды!${NC}"
    exit 1
fi

echo -e "\n${YELLOW}Сейчас откроется cfdisk для разметки СИСТЕМНОГО диска $SYS_DISK (112 ГБ).${NC}"
echo "Создайте строго 2 раздела по порядку:"
echo "  1) EFI System (512M - 1G)"
echo "  2) Linux filesystem (всё оставшееся место под систему /)"
read -rp "Нажмите Enter для запуска cfdisk..."
cfdisk "$SYS_DISK"

if [[ "$SYS_DISK" == *"nvme"* || "$SYS_DISK" == *"mmcblk"* ]]; then
    P_EFI="${SYS_DISK}p1"
    P_ROOT="${SYS_DISK}p2"
else
    P_EFI="${SYS_DISK}1"
    P_ROOT="${SYS_DISK}2"
fi

echo -e "\n${RED}ВНИМАНИЕ! Будут полностью отформатированы:${NC}"
echo "  EFI (/boot/efi): $P_EFI"
echo "  Корень (/):      $P_ROOT"
echo "  Раздел /home:    $HOME_DISK (весь диск будет размечен в GPT + Btrfs)"
read -rp "Подтвердите удаление всех данных на обоих дисках [y/N]: " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "Отмена установки."
    exit 1
fi

echo -e "\n${YELLOW}[1/6] Разметка и форматирование дисков...${NC}"
mkfs.fat -F32 -n EFI "$P_EFI"
mkfs.btrfs -f -L ArchRoot "$P_ROOT"

wipefs -a "$HOME_DISK"
parted -s "$HOME_DISK" mklabel gpt mkpart primary btrfs 0% 100%
partprobe "$HOME_DISK"
sleep 2

if [[ "$HOME_DISK" == *"nvme"* || "$HOME_DISK" == *"mmcblk"* ]]; then
    P_HOME="${HOME_DISK}p1"
else
    P_HOME="${HOME_DISK}1"
fi
mkfs.btrfs -f -L ArchHome "$P_HOME"

echo -e "${YELLOW}[2/6] Создание и монтирование субтомов Btrfs...${NC}"
mount "$P_ROOT" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@snapshots
btrfs subvolume create /mnt/@var_log
umount /mnt

mount "$P_HOME" /mnt
btrfs subvolume create /mnt/@home
umount /mnt

BTRFS_OPTS="noatime,compress=zstd:1,space_cache=v2,discard=async"
mount -o "${BTRFS_OPTS},subvol=@" "$P_ROOT" /mnt
mkdir -p /mnt/{boot/efi,home,.snapshots,var/log}
mount -o "${BTRFS_OPTS},subvol=@snapshots" "$P_ROOT" /mnt/.snapshots
mount -o "${BTRFS_OPTS},subvol=@var_log" "$P_ROOT" /mnt/var/log
mount -o "${BTRFS_OPTS},subvol=@home" "$P_HOME" /mnt/home
mount "$P_EFI" /mnt/boot/efi

echo -e "${YELLOW}[3/6] Ускорение pacman в Live-среде...${NC}"
sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf
pacman -Sy --noconfirm archlinux-keyring

echo -e "${YELLOW}[4/6] Установка базовой системы, штатного ядра linux и заголовков...${NC}"
pacstrap -K /mnt base base-devel \
    linux linux-headers \
    linux-firmware intel-ucode btrfs-progs parted \
    networkmanager sudo nano git curl reflector

echo -e "${YELLOW}[5/6] Генерация /etc/fstab...${NC}"
genfstab -U /mnt >> /mnt/etc/fstab

echo -e "${YELLOW}[6/6] Запуск chroot.sh...${NC}"
if [[ -f "${SCRIPT_DIR}/chroot.sh" ]]; then
    cp "${SCRIPT_DIR}/chroot.sh" /mnt/root/chroot.sh
else
    curl -fsSL "https://slemen.github.io/Archlinux-acer-940mx/chroot.sh?t=$(date +%s)" -o /mnt/root/chroot.sh
fi
chmod +x /mnt/root/chroot.sh
arch-chroot /mnt /root/chroot.sh

rm -f /mnt/root/chroot.sh
umount -R /mnt

echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}Установка Arch Linux завершена! (Система на $SYS_DISK, /home на $HOME_DISK)${NC}"
echo -e "${GREEN}======================================================================${NC}"
read -rp "Перезагрузить компьютер сейчас? [Y/n]: " REBOOT_ANS
if [[ ! "$REBOOT_ANS" =~ ^[Nn]$ ]]; then
    reboot
fi
