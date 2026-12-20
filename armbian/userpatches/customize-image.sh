#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# Harden APT against random packet loss inside the chroot
cat > /etc/apt/apt.conf.d/80-retries << 'APT_EOF'
Acquire::Retries "10";
Acquire::http::Timeout "30";
Acquire::https::Timeout "30";
APT_EOF

# Keep uConsole reference sources inside /usr/src
mkdir -p /usr/src/uconsole-cm5-mainline
cp -f /tmp/overlay/panel-cwu50.c /usr/src/uconsole-cm5-mainline/ 2>/dev/null || true
cp -f /tmp/overlay/rk3588s-radxa-cm5-uconsole.dts /usr/src/uconsole-cm5-mainline/ 2>/dev/null || true

# Ensure Panthor Mali-G610 firmware symlink exists in Debian Trixie
if [ -f /lib/firmware/arm/mali/arch10.8/mali_csffw.bin ] && [ ! -e /lib/firmware/mali_csffw.bin ]; then
  ln -s arm/mali/arch10.8/mali_csffw.bin /lib/firmware/mali_csffw.bin
fi

# Lock uConsole DTB and consoleblank=0 in /boot/armbianEnv.txt
if [ -f /boot/armbianEnv.txt ]; then
  sed -i '/^fdtfile=/d; /^extraargs=/d' /boot/armbianEnv.txt
  echo "fdtfile=rockchip/rk3588s-radxa-cm5-uconsole.dtb" >> /boot/armbianEnv.txt
  echo "extraargs=consoleblank=0" >> /boot/armbianEnv.txt
fi

# Disable system sleep, suspend, and hibernation in systemd
mkdir -p /etc/systemd/sleep.conf.d
cat > /etc/systemd/sleep.conf.d/no-sleep.conf << 'SLEEP_EOF'
[Sleep]
AllowSuspend=no
AllowHibernation=no
AllowSuspendThenHibernate=no
AllowHybridSleep=no
SLEEP_EOF
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target || true

# Ignore suspend/hibernate/lid keys and idle actions in systemd-logind
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/no-suspend.conf << 'LOGIND_EOF'
[Login]
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
IdleAction=ignore
LOGIND_EOF

# Use lightweight X11 greeter for SDDM (avoids dual kwin_wayland DRM crash) while user logs into Plasma Wayland
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-uconsole.conf << 'SDDM_EOF'
[General]
DisplayServer=x11

[Theme]
Current=breeze
SDDM_EOF
rm -f /etc/sddm.conf.d/10-wayland.conf /var/lib/sddm/state.conf

# Seed 100%-scale kwinoutputconfig.json into /etc/skel (copied to new user created during Armbian first-boot wizard)
if [ -f /tmp/overlay/kwinoutputconfig.json ]; then
  mkdir -p /var/lib/sddm/.config /etc/skel/.config
  cp -f /tmp/overlay/kwinoutputconfig.json /var/lib/sddm/.config/kwinoutputconfig.json
  cp -f /tmp/overlay/kwinoutputconfig.json /etc/skel/.config/kwinoutputconfig.json
  chown -R sddm:sddm /var/lib/sddm 2>/dev/null || true
fi

# Disable KDE PowerDevil sleep, screen dimming, and DPMS screen-off defaults for new users
mkdir -p /etc/skel/.config /etc/xdg
cat > /etc/skel/.config/powermanagementprofilesrc << 'PM_EOF'
[AC][DPMSControl]
TurnOffScreenWhenIdle=false

[AC][DimDisplay]
DimDisplayWhenIdle=false

[AC][SuspendAndShutdown]
AutoSuspendAction=0

[Battery][DPMSControl]
TurnOffScreenWhenIdle=false

[Battery][DimDisplay]
DimDisplayWhenIdle=false

[Battery][SuspendAndShutdown]
AutoSuspendAction=0
PM_EOF

cat > /etc/xdg/powerdevilrc << 'POWER_EOF'
[AC][SuspendAndShutdown]
AutoSuspendAction=0

[Battery][SuspendAndShutdown]
AutoSuspendAction=0

[LowBattery][SuspendAndShutdown]
AutoSuspendAction=0
POWER_EOF

# Mainline dw-mipi-dsi2 first-enable boot wedge & resume workaround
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
systemctl enable uconsole-dsi-unwedge.service || true

# Blank machine-id for clean multi-device distribution
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id
