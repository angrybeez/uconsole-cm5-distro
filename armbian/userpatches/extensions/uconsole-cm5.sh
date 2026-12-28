function post_family_config__900_pin_uconsole_72() {
    display_alert "uConsole CM5" "Overriding rockchip64-edge 7.3 -> clean linux-7.2.y" "info"
    export KERNEL_MAJOR_MINOR="7.2"
    export KERNELBRANCH="branch:linux-7.2.y"
    export KERNELPATCHDIR="archive/uconsole-empty"
    export BOOT_FDT_FILE="rockchip/rk3588s-radxa-cm5-uconsole.dtb"
    export EXTRAWIFI="no"
    export KERNEL_DRIVERS_SKIP=(driver_rtw88 driver_rtw89 driver_rtl8811_rtl8821 driver_rtl8189fs driver_rtl8189es driver_rtl88x2bu driver_rtl88x2cs driver_rtl8822cs_bt driver_uwe5622 driver_aic8800)
}

function kernel_post_patching__inject_uconsole_files() {
    display_alert "uConsole CM5" "Injecting tdeval panel-cwu50.c and rk3588s-radxa-cm5-uconsole.dts" "info"

    cp -f "${SRC}/userpatches/overlay/panel-cwu50.c" drivers/gpu/drm/panel/panel-cwu50.c
    cp -f "${SRC}/userpatches/overlay/rk3588s-radxa-cm5-uconsole.dts" arch/arm64/boot/dts/rockchip/rk3588s-radxa-cm5-uconsole.dts
    cp -f "${SRC}/userpatches/overlay/ocp8178_bl.c" drivers/video/backlight/ocp8178_bl.c

    if ! grep -q "BACKLIGHT_OCP8178" drivers/video/backlight/Kconfig; then
        cat >> drivers/video/backlight/Kconfig << 'KCONF'

config BACKLIGHT_OCP8178
	tristate "OCP8178 Backlight Driver"
	depends on GPIOLIB && OF
	help
	  Say Y to enable the backlight driver for the OCP8178 LED driver
	  used on the ClockworkPi uConsole. Brightness is set over a
	  single-wire GPIO protocol.
KCONF
    fi

    if ! grep -q "ocp8178_bl.o" drivers/video/backlight/Makefile; then
        echo 'obj-$(CONFIG_BACKLIGHT_OCP8178) += ocp8178_bl.o' >> drivers/video/backlight/Makefile
    fi

    if ! grep -q "DRM_PANEL_CLOCKWORKPI_CWU50" drivers/gpu/drm/panel/Kconfig; then
        cat >> drivers/gpu/drm/panel/Kconfig << 'KCONF'

config DRM_PANEL_CLOCKWORKPI_CWU50
	tristate "ClockworkPi CWU50 DSI panel support"
	depends on DRM_MIPI_DSI
	depends on BACKLIGHT_CLASS_DEVICE
	help
	  Supports TXW500170B0 and TXW500170B0-BL (Dec 2025+).
KCONF
    fi

    if ! grep -q "panel-cwu50.o" drivers/gpu/drm/panel/Makefile; then
        echo 'obj-$(CONFIG_DRM_PANEL_CLOCKWORKPI_CWU50) += panel-cwu50.o' >> drivers/gpu/drm/panel/Makefile
    fi

    if ! grep -q "rk3588s-radxa-cm5-uconsole.dtb" arch/arm64/boot/dts/rockchip/Makefile; then
        sed -i '/rk3588s-radxa-cm5-io.dtb/a dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3588s-radxa-cm5-uconsole.dtb' \
            arch/arm64/boot/dts/rockchip/Makefile
    fi
}

function custom_kernel_config__uconsole_drivers() {
    # Announce config changes for kernel artifact hashing (must run even when .config is absent).
    kernel_config_modifying_hashes+=("CONFIG_DRM_PANEL_CLOCKWORKPI_CWU50=m")
    kernel_config_modifying_hashes+=("CONFIG_DRM_PANTHOR=m")
    kernel_config_modifying_hashes+=("CONFIG_I2C_GPIO=y")
    kernel_config_modifying_hashes+=("CONFIG_MFD_AXP20X=y")
    kernel_config_modifying_hashes+=("CONFIG_MFD_AXP20X_I2C=y")
    kernel_config_modifying_hashes+=("CONFIG_CHARGER_AXP20X=m")
    kernel_config_modifying_hashes+=("CONFIG_BATTERY_AXP20X=m")
    kernel_config_modifying_hashes+=("CONFIG_AXP20X_POWER=m")
    kernel_config_modifying_hashes+=("CONFIG_AXP20X_ADC=m")
    kernel_config_modifying_hashes+=("CONFIG_INPUT_AXP20X_PEK=m")
    kernel_config_modifying_hashes+=("CONFIG_REGULATOR_AXP20X=m")
    kernel_config_modifying_hashes+=("CONFIG_BACKLIGHT_OCP8178=m")

    if [ -f .config ]; then
        display_alert "uConsole CM5" "Enabling CWU50 panel, Panthor, and AXP20x kernel options" "info"
        ./scripts/config --module CONFIG_DRM_PANEL_CLOCKWORKPI_CWU50
        ./scripts/config --module CONFIG_DRM_PANTHOR
        ./scripts/config --enable CONFIG_I2C_GPIO
        ./scripts/config --enable CONFIG_MFD_AXP20X
        ./scripts/config --enable CONFIG_MFD_AXP20X_I2C
        ./scripts/config --module CONFIG_CHARGER_AXP20X
        ./scripts/config --module CONFIG_BATTERY_AXP20X
        ./scripts/config --module CONFIG_AXP20X_POWER
        ./scripts/config --module CONFIG_AXP20X_ADC
        ./scripts/config --module CONFIG_INPUT_AXP20X_PEK
        ./scripts/config --module CONFIG_REGULATOR_AXP20X
        ./scripts/config --module CONFIG_BACKLIGHT_OCP8178
    fi
}
