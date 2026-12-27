# uConsole CM5 Armbian Overlays

Shared build configs, kernel/device-tree overlays, and desktop tweaks for the Radxa CM5 in a ClockworkPi uConsole.

- **Armbian (`armbian/userpatches/`)**: Pinned to `linux-7.2.y` (`7.2.15`) KDE Plasma Wayland.
- **Debian (`debian/overlay/`)**: Planned shared overlay area.
- **Large images**: Publish `.img.xz` and `.sha` checksums via GitHub Releases rather than committing to Git.

## Building the Armbian image

### 1. Get the Armbian build framework

```bash
git clone https://github.com/armbian/build.git armbian-build
```

Then copy this repo's `armbian/userpatches/` into it (or run `scripts/apply-armbian-patches.sh` from this repo, defaulting to `$HOME/armbian-build/userpatches`).

### 2. Build (non-interactive)

```bash
cd armbian-build
sudo ./compile.sh uconsole-cm5 build \
  BUILD_DESKTOP=yes BUILD_MINIMAL=no \
  DESKTOP_ENVIRONMENT=kde-plasma \
  DESKTOP_ENVIRONMENT_CONFIG_NAME=config_base \
  DESKTOP_TIER=mid \
  KERNEL_CONFIGURE=no KERNEL_GIT=shallow \
  SET_OWNER_TO_UID=1000
```

Artifacts land in `armbian-build/output/images/` (`.img.xz` + `.sha` + `.txt`).

### 3. What the extension does

`userpatches/extensions/uconsole-cm5.sh` pins the kernel to a clean `linux-7.2.y` and injects the uConsole board support:

- `post_family_config__900_pin_uconsole_72` — pins `KERNELBRANCH=branch:linux-7.2.y`, sets `BOOT_FDT_FILE` to the uConsole DTB, skips unneeded wifi drivers.
- `kernel_post_patching__inject_uconsole_files` — copies `panel-cwu50.c` + the uConsole `.dts` into the kernel tree and wires up Kconfig/Makefile.
- `custom_kernel_config__uconsole_drivers` — enables the CWU50 panel, Panthor GPU, and AXP20x PMU options, registering them in `kernel_config_modifying_hashes` so Armbian's cache sees the change.

### 4. Gotchas (learned the hard way)

1. **Injection hook must be `kernel_post_patching`** — `post_patch_kernel_tree` isn't a real Armbian hook, so the panel/DTS silently never get built.
2. **`DESKTOP_TIER=mid` is required** — without it the build drops into an interactive desktop menu (exit 43, "dialog needs a TTY").
3. **`kernel_config_modifying_hashes` is required** — a `custom_kernel_config` hook that only edits `.config` is invisible to Armbian's cache, so it silently reuses a stale (broken) kernel.
4. **Iterating on the panel driver / DTS** — Armbian treats injected files as "not part of the artifact version." After editing `panel-cwu50.c` or the `.dts`, force a rebuild with `CLEAN_LEVEL="make-kernel,debs"` (or `sudo rm -rf cache/sources/linux-kernel-worktree output/debs/linux-*.deb`).

## Flashing to NVMe (⚠️ reformats the eMMC)

You can't just `dd` the NVMe and boot it on the uConsole — the bootloader has to be installed by Armbian's tooling:

1. Boot an SD card flashed with the image.
2. Run `sudo armbian-config` and use its **Install / Boot from NVMe** flow to install the running system to the NVMe (this also updates the bootloader).
3. Reboot and select the NVMe.

⚠️ This repartitions the **eMMC** (it becomes the boot + storage volume), wiping its previous contents — back up anything you need off it first.
