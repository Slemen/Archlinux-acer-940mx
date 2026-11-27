#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ПОСТ-УСТАНОВОЧНЫЙ СКРИПТ ДРАЙВЕРОВ NVIDIA 580xx ДЛЯ ARCH LINUX (GeForce 940MX)
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

if [[ $EUID -eq 0 ]]; then
    echo -e "${RED}Не запускайте этот скрипт напрямую от root! Запустите от обычного пользователя.${NC}"
    exit 1
fi

echo -e "${CYAN}Для установки и настройки драйверов NVIDIA требуются права администратора.${NC}"
sudo -v
while true; do sudo -n true; sleep 50; kill -0 "$$" || exit; done 2>/dev/null &

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}  УСТАНОВКА И НАСТРОЙКА ДРАЙВЕРОВ NVIDIA 580xx (GeForce 940MX)        ${NC}"
echo -e "${CYAN}======================================================================${NC}"

echo -e "\n${YELLOW}[1/6] Проверка репозитория [multilib] в /etc/pacman.conf...${NC}"
if grep -q "^#\[multilib\]" /etc/pacman.conf; then
    sudo sed -i '/^#\[multilib\]/{N;s/#\[multilib\]\n#Include = \/etc\/pacman.d\/mirrorlist/\[multilib\]\nInclude = \/etc\/pacman.d\/mirrorlist/}' /etc/pacman.conf
    echo -e "${GREEN}✔ Репозиторий [multilib] активирован.${NC}"
else
    echo -e "${GREEN}✔ Репозиторий [multilib] уже включён.${NC}"
fi

echo -e "${YELLOW}[2/6] Установка пакетов nvidia-580xx-dkms (AUR), nvidia-prime и Vulkan...${NC}"
sudo pacman -Syu --noconfirm --needed \
    linux-headers dkms nvidia-prime \
    vulkan-icd-loader lib32-vulkan-icd-loader vulkan-tools mesa-utils

yay -S --noconfirm --needed \
    nvidia-580xx-dkms nvidia-580xx-utils lib32-nvidia-580xx-utils \
    nvidia-580xx-settings opencl-nvidia-580xx lib32-opencl-nvidia-580xx
echo -e "${GREEN}✔ Драйверы NVIDIA 580xx и утилита prime-run успешно установлены.${NC}"

echo -e "${YELLOW}[3/6] Добавление модулей NVIDIA в /etc/mkinitcpio.conf...${NC}"
sudo cp -n /etc/mkinitcpio.conf /etc/mkinitcpio.conf.bak
if ! grep -q "nvidia_drm" /etc/mkinitcpio.conf; then
    sudo sed -i 's/^MODULES=(\(.*\))/MODULES=(\1 nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' /etc/mkinitcpio.conf
    sudo sed -i 's/MODULES=( /MODULES=(/' /etc/mkinitcpio.conf
    echo -e "${GREEN}✔ Модули nvidia, nvidia_modeset, nvidia_uvm, nvidia_drm добавлены.${NC}"
else
    echo -e "${GREEN}✔ Модули NVIDIA уже присутствуют в mkinitcpio.conf.${NC}"
fi

echo -e "${YELLOW}[4/6] Настройка параметров GRUB для KDE Plasma (Maxwell 940MX)...${NC}"
if [[ -f /etc/default/grub ]]; then
    sudo cp -n /etc/default/grub /etc/default/grub.bak
    if ! grep -q "nvidia-drm.modeset=1" /etc/default/grub; then
        sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 nvidia-drm.modeset=1"/' /etc/default/grub
        echo -e "${GREEN}✔ Параметр nvidia-drm.modeset=1 добавлен в GRUB.${NC}"
    else
        echo -e "${GREEN}✔ Параметр nvidia-drm.modeset=1 уже прописан в GRUB.${NC}"
    fi
fi

echo -e "${YELLOW}[5/6] Настройка служб сна NVIDIA и параметров modprobe...${NC}"
sudo tee /etc/modprobe.d/nvidia.conf > /dev/null << 'EOF'
options nvidia_drm modeset=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
EOF

sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service
echo -e "${GREEN}✔ Службы сохранения видеопамяти включены.${NC}"

echo -e "${YELLOW}[6/6] Создание pacman-хука /etc/pacman.d/hooks/nvidia.hook и пересборка initramfs...${NC}"
sudo mkdir -p /etc/pacman.d/hooks
sudo tee /etc/pacman.d/hooks/nvidia.hook > /dev/null << 'EOF'
[Trigger]
Operation=Install
Operation=Upgrade
Operation=Remove
Type=Package
Target=nvidia-580xx-dkms
Target=linux

[Action]
Description=Обновление модулей NVIDIA в initcpio
Depends=mkinitcpio
When=PostTransaction
NeedsTargets
Exec=/bin/sh -c 'while read -r trg; do case $trg in linux*) exit 0; esac; done; /usr/bin/mkinitcpio -P'
EOF

sudo mkinitcpio -P
if [[ -f /etc/default/grub ]]; then
    sudo grub-mkconfig -o /boot/grub/grub.cfg
fi

echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}Установка драйверов NVIDIA 580xx завершена! Перезагрузите систему.     ${NC}"
echo -e "${GREEN}======================================================================${NC}"
