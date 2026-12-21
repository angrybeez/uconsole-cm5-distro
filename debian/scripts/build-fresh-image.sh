#!/usr/bin/env bash
set -euo pipefail

WORKDIR="$HOME/uconsole-clean-build"
KDIR="$WORKDIR/linux-7.2"
REPO_DIR="$WORKDIR/uconsole-radxa-cm5-mainline"
KWIN_CFG="$WORKDIR/kwinoutputconfig.json"
IMG="$WORKDIR/uconsole-radxa-cm5-debian13-kde-7.2.img"
MNT="/mnt/uconsole-fresh"

cd "$WORKDIR"

if [ ! -f "$KDIR/arch/arm64/boot/Image" ]; then
  echo "ERROR: Kernel Image missing in $KDIR. Complete Step 3 first."
  exit 1
fi
KREL=$(cat "$KDIR/include/config/kernel.release")

echo "[1/9] Locating active boot disk to extract U-Boot sectors..."
ACTIVE_ROOT=$(findmnt -n -o SOURCE /)
BOOT_DISK="/dev/$(lsblk -no pkname "$ACTIVE_ROOT")"
DISK_NAME=$(basename "$BOOT_DISK")
P1_START=$(cat "/sys/class/block/${DISK_NAME}p1/start")

if [ "$P1_START" -lt 16384 ]; then
  echo "ERROR: Partition 1 starts too early ($P1_START) on $BOOT_DISK. Aborting."
  exit 1
fi
if [ "$P1_START" -gt 32768 ]; then
  P1_START=32768
fi
UBOOT_SECTORS=$((P1_START - 64))
echo "      Extracting $UBOOT_SECTORS sectors (64..$((P1_START - 1))) from $BOOT_DISK."

echo "[2/9] Creating fresh 8GB raw image & GPT layout..."
rm -f "$IMG" "${IMG}.xz" "${IMG}.xz.sha256"
truncate -s 8G "$IMG"

parted -s "$IMG" mklabel gpt
parted -s "$IMG" mkpart rootfs ext4 16MiB 100%
parted -s "$IMG" set 1 legacy_boot on

echo "[3/9] Writing Rockchip U-Boot bootloader into image..."
dd if="$BOOT_DISK" of="$IMG" bs=512 skip=64 seek=64 count="$UBOOT_SECTORS" conv=notrunc status=progress

echo "[4/9] Formatting fresh ext4 root filesystem..."
LOOPDEV=$(losetup --show -fP "$IMG")
cleanup() {
  sync
  umount -R "$MNT" 2>/dev/null || true
  losetup -d "$LOOPDEV" 2>/dev/null || true
}
trap cleanup EXIT

mkfs.ext4 -F -L rootfs "${LOOPDEV}p1"
PARTUUID=$(blkid -s PARTUUID -o value "${LOOPDEV}p1")
echo "      Fresh image PARTUUID: $PARTUUID"

mkdir -p "$MNT"
mount "${LOOPDEV}p1" "$MNT"

echo "[5/9] Bootstrapping clean Debian 13 (Trixie) arm64 rootfs from Debian mirrors..."
debootstrap --arch=arm64 --components=main,contrib,non-free,non-free-firmware \
  trixie "$MNT" http://deb.debian.org/debian

echo "[6/9] Deploying freshly compiled Linux ${KREL}, DTB, modules, and extlinux.conf..."
mkdir -p "$MNT/boot/dtb-7.2" "$MNT/boot/extlinux" "$MNT/lib/modules"
cp "$KDIR/arch/arm64/boot/Image" "$MNT/boot/Image-7.2"
cp "$KDIR/arch/arm64/boot/dts/rockchip/rk3588s-radxa-cm5-uconsole.dtb" "$MNT/boot/dtb-7.2/"

if [ -d "$HOME/staging/modules-7.2/lib/modules/$KREL" ]; then
  rsync -a --no-o --no-g "$HOME/staging/modules-7.2/lib/modules/$KREL" "$MNT/lib/modules/"
else
  make -C "$KDIR" INSTALL_MOD_PATH="$MNT" modules_install
fi

if [ -d "$REPO_DIR/runtime" ]; then
  mkdir -p "$MNT/opt/uconsole-mainline-runtime"
  cp -a "$REPO_DIR/runtime/." "$MNT/opt/uconsole-mainline-runtime/"
fi

if [ -f "$KWIN_CFG" ]; then
  cp "$KWIN_CFG" "$MNT/root/kwinoutputconfig.json"
fi

cat > "$MNT/boot/extlinux/extlinux.conf" << EXTLINUX
default uconsole-72-mainline
timeout 20
menu title uConsole Radxa CM5 Debian 13 Boot Menu

label uconsole-72-mainline
    menu label Debian 13 Trixie KDE Wayland (Mainline Linux ${KREL})
    kernel /boot/Image-7.2
    fdt /boot/dtb-7.2/rk3588s-radxa-cm5-uconsole.dtb
    append root=PARTUUID=${PARTUUID} rootfstype=ext4 rootwait rw console=ttyS4,1500000 console=tty1 consoleblank=0 loglevel=3 quiet panic=10
EXTLINUX

echo "[7/9] Configuring chroot & installing KDE Plasma 6 Wayland + SDDM..."
mount --bind /dev "$MNT/dev"
mount --bind /dev/pts "$MNT/dev/pts"
mount -t proc proc "$MNT/proc"
mount -t sysfs sysfs "$MNT/sys"
cp -L /etc/resolv.conf "$MNT/etc/resolv.conf"

cat > "$MNT/root/setup-chroot.sh" << 'CHROOT_EOF'
#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "uconsole-cm5" > /etc/hostname
cat > /etc/hosts << 'HOSTS'
127.0.0.1   localhost
127.0.1.1   uconsole-cm5
::1         localhost ip6-localhost ip6-loopback
HOSTS

cat > /etc/apt/sources.list << 'APT'
deb http://deb.debian.org/debian trixie main contrib non-free non-free-firmware
deb http://deb.debian.org/debian trixie-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security trixie-security main contrib non-free non-free-firmware
APT

cat > /etc/fstab << 'FSTAB'
LABEL=rootfs  /  ext4  defaults,noatime,errors=remount-ro  0  1
FSTAB

echo "sddm shared/default-x-display-manager select sddm" | debconf-set-selections

apt-get update
apt-get install -y \
  locales sudo systemd-timesyncd openssh-server network-manager wireless-regdb \
  wpasupplicant iw rfkill parted e2fsprogs cloud-guest-utils zram-tools \
  firmware-misc-nonfree firmware-realtek firmware-mediatek firmware-atheros \
  libgl1-mesa-dri libegl-mesa0 mesa-vulkan-drivers mesa-utils \
  kde-plasma-desktop plasma-nm plasma-pa powerdevil kscreen \
  sddm sddm-theme-breeze konsole dolphin firefox-esr \
  pipewire-audio wireplumber htop git curl vim nano

# Ensure Panthor Mali-G610 CSF firmware symlink exists
if [ -f /lib/firmware/arm/mali/arch10.8/mali_csffw.bin ] && [ ! -e /lib/firmware/mali_csffw.bin ]; then
  ln -s arm/mali/arch10.8/mali_csffw.bin /lib/firmware/mali_csffw.bin
fi

sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
update-locale LANG=en_US.UTF-8

# Default user: clockwork / clockwork
if ! id -u clockwork >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,video,render,input,audio,plugdev,netdev,dialout clockwork
fi
echo "clockwork:clockwork" | chpasswd
echo "root:clockwork" | chpasswd

# Verified SDDM Wayland configuration (no labwc/greetd/waybar installed)
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-wayland.conf << 'SDDM'
[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_SHELL_INTEGRATION=layer-shell

[Wayland]
CompositorCommand=kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1

[Theme]
Current=breeze
SDDM

# Seed 100%-scale kwinoutputconfig.json for sddm, clockwork, and /etc/skel
mkdir -p /var/lib/sddm/.config /home/clockwork/.config /etc/skel/.config
if [ -f /root/kwinoutputconfig.json ]; then
  cp /root/kwinoutputconfig.json /var/lib/sddm/.config/kwinoutputconfig.json
  cp /root/kwinoutputconfig.json /home/clockwork/.config/kwinoutputconfig.json
  cp /root/kwinoutputconfig.json /etc/skel/.config/kwinoutputconfig.json
  rm -f /root/kwinoutputconfig.json
fi
chown -R sddm:sddm /var/lib/sddm
chown -R clockwork:clockwork /home/clockwork/.config

# Disable KDE PowerDevil auto-suspend out of the box (prevents mainline DSI sleep wedge)
mkdir -p /etc/xdg
cat > /etc/xdg/powerdevilrc << 'POWER_EOF'
[AC][SuspendAndShutdown]
AutoSuspendAction=0

[Battery][SuspendAndShutdown]
AutoSuspendAction=0

[LowBattery][SuspendAndShutdown]
AutoSuspendAction=0
POWER_EOF

# Mainline dw-mipi-dsi2 first-enable boot wedge fix before SDDM starts
cat > /etc/systemd/system/uconsole-dsi-unwedge.service << 'DSI_EOF'
[Unit]
Description=Cycle uConsole DSI framebuffer to clear mainline dw-mipi-dsi2 first-enable wedge
After=systemd-modules-load.service
Before=sddm.service display-manager.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'if [ -e /sys/class/graphics/fb0/blank ]; then echo 1 > /sys/class/graphics/fb0/blank; sleep 0.3; echo 0 > /sys/class/graphics/fb0/blank; fi'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
DSI_EOF

# First-boot partition auto-expand & unique SSH host key generation
rm -f /etc/ssh/ssh_host_*
cat > /usr/local/sbin/uconsole-firstboot.sh << 'FB_EOF'
#!/usr/bin/env bash
set -e
ROOT_PART=$(findmnt -n -o SOURCE /)
ROOT_DISK="/dev/$(lsblk -no pkname "$ROOT_PART")"
PART_NUM=$(echo "$ROOT_PART" | grep -o '[0-9]*$')

growpart "$ROOT_DISK" "$PART_NUM" || true
resize2fs "$ROOT_PART" || true

NEW_PARTUUID=$(blkid -s PARTUUID -o value "$ROOT_PART")
if [ -n "$NEW_PARTUUID" ] && [ -f /boot/extlinux/extlinux.conf ]; then
  sed -i "s/root=PARTUUID=[^ ]*/root=PARTUUID=${NEW_PARTUUID}/g" /boot/extlinux/extlinux.conf
fi

ssh-keygen -A
systemctl disable uconsole-firstboot.service
rm -f /etc/systemd/system/uconsole-firstboot.service
FB_EOF
chmod +x /usr/local/sbin/uconsole-firstboot.sh

cat > /etc/systemd/system/uconsole-firstboot.service << 'FBSVC_EOF'
[Unit]
Description=First-boot filesystem expansion and SSH key generation
After=local-fs.target
Before=ssh.service sddm.service display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/uconsole-firstboot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
FBSVC_EOF

# Explicitly lock graphical.target and display-manager.service symlink to SDDM
echo "/usr/sbin/sddm" > /etc/X11/default-display-manager
systemctl set-default graphical.target
systemctl enable --force sddm.service
ln -sf /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service

systemctl enable NetworkManager.service
systemctl enable ssh.service
systemctl enable zramswap.service || true
systemctl enable uconsole-dsi-unwedge.service
systemctl enable uconsole-firstboot.service

# Blank machine-id so systemd generates a unique ID per board on first boot
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id

apt-get clean
rm -rf /var/lib/apt/lists/*
CHROOT_EOF

chmod +x "$MNT/root/setup-chroot.sh"
chroot "$MNT" /root/setup-chroot.sh
rm -f "$MNT/root/setup-chroot.sh"

# Zero unused ext4 blocks for maximum xz compression
dd if=/dev/zero of="$MNT/zero.fill" bs=1M status=none || true
rm -f "$MNT/zero.fill"

echo "[8/9] Unmounting chroot and detaching loop device..."
sync
umount -R "$MNT"
losetup -d "$LOOPDEV"
trap - EXIT

echo "[9/9] Compressing clean image to .img.xz & generating SHA256..."
xz -z -6 -T0 -v "$IMG"
sha256sum "${IMG}.xz" | tee "${IMG}.xz.sha256"

echo "============================================================"
echo "DONE! Fresh from-scratch Debian 13 KDE Wayland image ready:"
ls -lh "${IMG}.xz" "${IMG}.xz.sha256"
echo "============================================================"
