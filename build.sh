#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Aurora Kernel (Linux 6.12) unified build script for Samsung Galaxy A73 5G (SM-A736B / a73xq)
#
# Usage:
#   ./build.sh [step ...]        (default: all)
#
# Steps:
#   gki          Build Linux 6.12 GKI Image + GKI modules (out/gki, gki_defconfig + a73xq_gki.fragment)
#   config       Configure out/lahaina with a73xq_gki.fragment + lahaina_perf.fragment + qcom-soc Kconfig
#   soc          Stage & build SM7325 (lahaina/yupik) SoC modules
#   dtbs         Build base yupik DTB from arch/arm64/boot/dts/vendor
#   collect      Collect out/dist (Image, DTB, stripped modules, depmod) + out/sdk
#   hydrate      Restore out/lahaina + symvers from cached out/sdk
#   secure       Build ioncompat + securemsm modules
#   display      Build mm-drivers + lcd + sec_panel_notifier_v2 + msm_drm + qfprom-sys + msm_kgsl
#   touch        Build sec_core + Synaptics S3908 touch + sec_vibrator + dc_vibrator
#   wifibt       Build subsys_compat + btpower + bt_fm_slim + WCN6750 wlan-platform + wlan.ko
#   compat       Build frpc-adsprpc + a52sxq_bwcompat + a52sxq_dsp_boot (WALT/LPM/DCVS/Aurora tune)
#   power        Build A73 S2MU106 + SM5451 + sec-battery + USB-PD + thermistors + leds + s2mpb03
#   audio        Build Bolero + Q6/ADSP + Cirrus Logic CS35L41 stereo amps + sec_audio_sysfs
#   video        Build Venus/iris2 msm-vidc.ko
#   fingerprint  Build Goodix GW9558X fingerprint modules
#   modem        Build dataipa + datarmnet + datarmnet-ext + a52_modem_guard + dev_ril_bridge
#   nfc          Build NXP PN547 nfc_sec.ko
#   sensors      Build adsp_factory_dlkm.ko
#   oneui        Build Samsung OneUI compat modules + exfat_aurora.ko + ntfs3.ko
#   camera       Build Spectra 6.12 camera.ko + i2c-gpio.ko
#   modules      Build all techpack/vendor modules above
#   zip          Package flashable TWRP zip (set FLAVOR=oneui|aosp, BUILD_NAME=aurora-v1.9)
#   all          Full clean build from GKI through flashable TWRP zip

set -euo pipefail

TOP=$(cd "$(dirname "$0")" && pwd)
OUT=$TOP/out
GKI=$OUT/gki
LAH=$OUT/lahaina
DIST=$OUT/dist
SDK=$OUT/sdk
MODS=$OUT/modules
SOC_SRC=$TOP/techpack/qcom-soc
SOC_STG=$OUT/soc-repo-staging
TP=$TOP/techpack

CLANG=${CLANG:-${ANDROID_TREE:-$HOME/android}/prebuilts/clang/host/linux-x86/clang-r536225/bin}
RUSTBIN=${RUSTBIN:-$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin}
BINDGEN=${BINDGEN:-${ANDROID_TREE:-$HOME/android}/prebuilts/clang-tools/linux-x86/bin/bindgen}
export LIBCLANG_PATH="${LIBCLANG_PATH:-$(dirname "$CLANG")/lib}"
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-Aurora}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-Aurora-v2.1}"
export KBUILD_GENDWARFKSYMS_STABLE=1
J=${J:-$(nproc)}
FLAVOR=${FLAVOR:-oneui}
BUILD_NAME=${BUILD_NAME:-aurora-v2.1}

RUSTARGS=(RUSTC="$RUSTBIN/rustc" HOSTRUSTC="$RUSTBIN/rustc" BINDGEN="$BINDGEN")
KMAKE=(make -C "$TOP" ARCH=arm64 LLVM="$CLANG/" KBUILD_GENDWARFKSYMS_STABLE=1 "${RUSTARGS[@]}")
MMAKE=(make -C "$TOP" O="$LAH" ARCH=arm64 LLVM="$CLANG/" KBUILD_GENDWARFKSYMS_STABLE=1 KCONFIG_EXT_PREFIX="$SOC_SRC/" -j"$J")
SOC_SYM="$SOC_STG/build/Module.symvers"
SOC_INC="-I$SOC_STG/include -I$SOC_STG/include/uapi"

mkdir -p "$OUT" "$MODS"

strip_ko() {
	local src=$1 dst=$2
	[ -s "$src" ] || { echo "FATAL: missing built module $src" >&2; exit 1; }
	"$CLANG/llvm-strip" --strip-debug -o "$dst" "$src"
}

ensure_soc_staging() {
	if [ -d "$SOC_STG/include" ] && [ -f "$SOC_STG/build/Makefile" ]; then
		return 0
	fi
	echo "== staging out/soc-repo-staging from drivers/, net/, techpack/qcom-soc =="
	mkdir -p "$SOC_STG"
	rsync -a --prune-empty-dirs --include='/drivers/' --include='/drivers/**/' --include='/net/' \
		--include='/net/**/' --include='*.c' --include='*.h' --exclude='*' "$TOP/" "$SOC_STG/"
	sed -n 's/^ *"\(\(lib\|sound\)\/[^"]*\)",$/\1/p' "$SOC_SRC/common_sources.bzl" | while read -r f; do
		[ -f "$TOP/$f" ] && install -D -p -m644 "$TOP/$f" "$SOC_STG/$f"
	done
	rsync -a "$SOC_SRC/" "$SOC_STG/"
	for rec in \
		'drivers/regulator/qti_fixed_regulator.c|drivers/regulator/fixed.c|drivers/regulator/fixed.diff' \
		'drivers/dma/qcom/gpi_fixed.c|drivers/dma/qcom/gpi.c|drivers/dma/qcom/gpi_fix.diff' \
		'drivers/net/virtio_net.c|drivers/net/virtio_net.c|drivers/net/virtio_net_fix.diff'; do
		local dst=${rec%%|*} tmp=${rec#*|}
		local src=${tmp%%|*} diff=${tmp#*|}
		mkdir -p "$SOC_STG/$(dirname "$dst")"
		patch --follow-symlinks -p0 --batch -s -o "$SOC_STG/$dst.new" -i "$SOC_SRC/$diff" "$TOP/$src"
		cmp -s "$SOC_STG/$dst.new" "$SOC_STG/$dst" 2>/dev/null && rm "$SOC_STG/$dst.new" || mv "$SOC_STG/$dst.new" "$SOC_STG/$dst"
	done
}

step_gki() {
	echo "== [gki] Building Linux 6.12 GKI Image + modules =="
	rm -f "$TOP"/localversion* "$TOP/.scmversion"
	"${KMAKE[@]}" O="$GKI" gki_defconfig >/dev/null
	( cd "$TOP" && ARCH=arm64 LLVM="$CLANG/" \
		scripts/kconfig/merge_config.sh -m -O "$GKI" "$GKI/.config" "$TOP/arch/arm64/configs/vendor/a73xq_gki.fragment" >/dev/null )
	"${KMAKE[@]}" O="$GKI" olddefconfig >/dev/null
	"${KMAKE[@]}" O="$GKI" KCFLAGS="-D__ANDROID_COMMON_KERNEL__" -j"$J" Image modules 2>&1 | tee "$OUT/gki.log" | grep -E 'error:|Error [0-9]|^make.*\*\*\*' || true
	[ -f "$GKI/arch/arm64/boot/Image" ] && [ -f "$GKI/Module.symvers" ]
	python3 -I "$TOP/scripts/aurora/check-kmi.py" "$TOP/gki/aarch64/abi.stg" "$GKI/Module.symvers"
}

step_config() {
	echo "== [config] Preparing out/lahaina with a73xq_gki.fragment + lahaina_perf.fragment =="
	"${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" gki_defconfig >/dev/null
	( cd "$TOP" && ARCH=arm64 LLVM="$CLANG/" KCONFIG_EXT_PREFIX="$SOC_SRC/" \
		scripts/kconfig/merge_config.sh -m -O "$LAH" "$LAH/.config" \
		"$TOP/arch/arm64/configs/vendor/a73xq_gki.fragment" \
		"$TOP/arch/arm64/configs/vendor/lahaina_perf.fragment" >/dev/null )
	"${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" olddefconfig >/dev/null
	"${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" -j"$J" modules_prepare 2>&1 | tail -3
	cp "$GKI/Module.symvers" "$LAH/Module.symvers"
	ln -sfn "$GKI/vmlinux" "$LAH/vmlinux"
}

step_soc() {
	echo "== [soc] Building SM7325 qcom-soc modules =="
	ensure_soc_staging
	"${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" KERNEL_SRC="$TOP" SOC_STAGING="$SOC_STG" M="$SOC_STG/build" -j"$J" modules \
		2>&1 | tee "$OUT/soc.log" | grep -E 'error:|Error |ERROR|undefined!|^make.*\*\*\*' || true
	grep -q '\*\*\*' "$OUT/soc.log" && return 1 || return 0
}

step_dtbs() {
	echo "== [dtbs] Building base yupik DTB =="
	DTC_INCLUDE="$SOC_SRC/include" "${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" \
		DTC_FLAGS=-@ dtstree=arch/arm64/boot/dts/vendor -j"$J" dtbs \
		2>&1 | tee "$OUT/dtbs.log" | grep -E 'fatal error|Error [0-9]|\*\*\*' || true
	grep -q '\*\*\*' "$OUT/dtbs.log" && return 1 || return 0
}

step_collect() {
	echo "== [collect] Collecting out/dist + out/sdk =="
	rm -rf "$DIST"
	mkdir -p "$DIST/dtb"
	cp "$GKI/arch/arm64/boot/Image" "$GKI/System.map" "$DIST/"
	cp "$LAH/.config" "$DIST/lahaina_perf.config"
	cp "$GKI/.config" "$DIST/gki.config"
	for f in yupik.dtb yupik-hsp.dtb yupik-iot.dtb yupik-idp-overlay.dtbo yupik-qrd-overlay.dtbo yupik-atp-overlay.dtbo; do
		cp "$LAH/arch/arm64/boot/dts/vendor/qcom/$f" "$DIST/dtb/"
	done
	"${KMAKE[@]}" O="$GKI" INSTALL_MOD_PATH="$DIST" INSTALL_MOD_STRIP=1 modules_install >/dev/null
	"${KMAKE[@]}" O="$LAH" KCONFIG_EXT_PREFIX="$SOC_SRC/" KERNEL_SRC="$TOP" SOC_STAGING="$SOC_STG" M="$SOC_STG/build" \
		INSTALL_MOD_PATH="$DIST" INSTALL_MOD_STRIP=1 modules_install 2>&1 >/dev/null | grep -v 'Skipping depmod' || true
	local krel
	krel=$(ls "$DIST/lib/modules")
	find "$GKI" -name '*.ko' -printf '%f\n' | sort > "$DIST/modules-gki.list"
	find "$SOC_STG" -name '*.ko' -printf '%f\n' | sort > "$DIST/modules-soc.list"
	depmod -b "$DIST" -F "$DIST/System.map" -e "$krel" 2>&1 | tee "$OUT/depmod.log" | head -20
	python3 -I "$TOP/scripts/aurora/first-stage.py" "$DIST"

	rm -rf "$SDK"
	mkdir -p "$SDK/lahaina" "$SDK/soc-include" "$SDK/kernel-include"
	rsync -a --exclude=vmlinux --exclude=source "$LAH/" "$SDK/lahaina/"
	cp "$GKI/vmlinux" "$SDK/vmlinux"
	cp "$SOC_SYM" "$SDK/soc-Module.symvers"
	cp -a "$SOC_SRC/include/dt-bindings" "$SDK/soc-include/"
	cp -a "$TOP/include/dt-bindings" "$SDK/kernel-include/"
	echo "dist: $krel, Image $(stat -c %s "$DIST/Image") bytes"
}

step_hydrate() {
	echo "== [hydrate] Restoring out/lahaina + symvers from cached out/sdk =="
	rm -rf "$LAH"
	mkdir -p "$LAH" "$SOC_STG/build"
	rsync -a "$SDK/lahaina/" "$LAH/"
	ln -sfn "$SDK/vmlinux" "$LAH/vmlinux"
	ln -sfn "$TOP" "$LAH/source"
	cp "$SDK/soc-Module.symvers" "$SOC_SYM"
	ensure_soc_staging
	cp "$SDK/soc-Module.symvers" "$SOC_SYM"
}

step_secure() {
	echo "== [secure] Building ioncompat + securemsm =="
	ensure_soc_staging
	local ion="$TP/secure/ioncompat"
	local sm="$TP/secure/securemsm"
	"${MMAKE[@]}" M="$ion" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" SOCINCLUDE="$SOC_INC" modules
	"${MMAKE[@]}" M="$sm/src" SSG_MODULE_ROOT="$sm/src" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		CONFIG_ARCH_LAHAINA=y CONFIG_DISABLE_TEST_MODULES=y CONFIG_QSEECOM=m \
		SOCINCLUDE="$SOC_INC" KCFLAGS="-I$sm" modules > "$OUT/securemsm.build.log" 2>&1
	local dst="$MODS/secure"
	rm -rf "$dst" && mkdir -p "$dst/smcinvoke-compat"
	strip_ko "$ion/ioncompat.ko" "$dst/ioncompat.ko"
	for m in qseecom_dlkm.ko smcinvoke_dlkm.ko qce50_dlkm.ko qcedev-mod_dlkm.ko; do
		strip_ko "$sm/src/$m" "$dst/$m"
	done
	"${MMAKE[@]}" M="$sm/src" SSG_MODULE_ROOT="$sm/src" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		CONFIG_ARCH_LAHAINA=y CONFIG_DISABLE_TEST_MODULES=y CONFIG_QSEECOM=m CONFIG_QCOM_SI_CORE= \
		SOCINCLUDE="$SOC_INC" KCFLAGS="-I$sm" modules >> "$OUT/securemsm.build.log" 2>&1
	strip_ko "$sm/src/smcinvoke_dlkm.ko" "$dst/smcinvoke-compat/smcinvoke_dlkm.ko"
	cp "$ion/Module.symvers" "$dst/ioncompat.symvers"
	ls -lh "$dst"
}

step_display() {
	echo "== [display] Building mm-drivers + display + qfprom-sys + msm_kgsl =="
	ensure_soc_staging
	local mm="$TP/mm-drivers"
	local disp="$TP/display"
	local gpu="$TP/graphics"
	local fence="-I$mm/hw_fence/include -I$mm/sync_fence/include"

	"${MMAKE[@]}" M="$mm" MM_ROOT="$mm" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y SOCINCLUDE="$SOC_INC" modules > "$OUT/mm-drivers.build.log" 2>&1
	"${MMAKE[@]}" M="$disp/sec_panel_notifier_v2" modules > "$OUT/sec_panel_notifier.build.log" 2>&1
	"${MMAKE[@]}" M="$disp/lcd_class" modules > "$OUT/lcd_class.build.log" 2>&1
	"${MMAKE[@]}" M="$disp/display-drivers" DISPLAY_ROOT="$disp/display-drivers" \
		KBUILD_EXTRA_SYMBOLS="$SOC_SYM $mm/Module.symvers $disp/sec_panel_notifier_v2/Module.symvers $disp/lcd_class/Module.symvers" \
		CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y CONFIG_DRM_MSM=m CONFIG_DISPLAY_SAMSUNG=y \
		SOCINCLUDE="$SOC_INC $fence -I$mm/msm_ext_display/include" modules > "$OUT/display.build.log" 2>&1
	"${MMAKE[@]}" M="$TP/samsung/qfprom-sys" modules > "$OUT/qfprom-sys.build.log" 2>&1
	"${MMAKE[@]}" M="$gpu" KGSL_PATH="$gpu" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y KGSL_RECLAIM=n \
		KCFLAGS="-I$TOP/drivers/devfreq" SOCINCLUDE="$SOC_INC $fence" modules > "$OUT/kgsl.build.log" 2>&1

	local dst="$MODS/display"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$disp/lcd_class/lcd.ko" "$dst/lcd.ko"
	strip_ko "$disp/sec_panel_notifier_v2/sec_panel_notifier_v2.ko" "$dst/sec_panel_notifier_v2.ko"
	strip_ko "$mm/msm_ext_display/msm_ext_display.ko" "$dst/msm_ext_display.ko"
	strip_ko "$disp/display-drivers/msm/msm_drm.ko" "$dst/msm_drm.ko"
	strip_ko "$TP/samsung/qfprom-sys/qfprom-sys.ko" "$dst/qfprom-sys.ko"
	strip_ko "$gpu/msm_kgsl.ko" "$dst/msm_kgsl.ko"
	cp "$mm/Module.symvers" "$dst/mm-drivers.symvers"
	ls -lh "$dst"
}

step_touch() {
	echo "== [touch] Building sec_core + Synaptics S3908 + dc_vibrator =="
	local sc="$TP/samsung/sec_core"
	local ts="$TP/samsung/touch/src"
	local vb="$TP/samsung/vibrator/src-a73"
	"${MMAKE[@]}" M="$sc" modules
	"${MMAKE[@]}" M="$ts" KBUILD_EXTRA_SYMBOLS="$sc/Module.symvers" SEC_INPUT_VBUS=1 modules
	"${MMAKE[@]}" M="$vb" modules
	local dst="$MODS/touch"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$sc/sec_core.ko" "$dst/sec_core.ko"
	for m in sec_tsp_log.ko sec_input_notifier.ko sec_cmd.ko sec_secure_touch.ko \
	         sec_common_fn.ko sec_tclm_v2.ko sec_tsp_dumpkey.ko synaptics_ts.ko; do
		strip_ko "$ts/$m" "$dst/$m"
	done
	strip_ko "$vb/sec_vibrator.ko" "$dst/sec_vibrator.ko"
	strip_ko "$vb/dc_vibrator.ko" "$dst/dc_vibrator.ko"
	cp "$sc/Module.symvers" "$dst/sec_core.symvers"
	ls -lh "$dst"
}

step_wifibt() {
	echo "== [wifibt] Building subsys_compat + BT + WCN6750 WLAN =="
	ensure_soc_staging
	local wl="$TP/wlan"
	"${MMAKE[@]}" M="$wl/subsys_compat" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" modules
	"${MMAKE[@]}" M="$wl/bt/btpower" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" modules
	"${MMAKE[@]}" M="$wl/bt/btfmslim" SOC_REPO="$SOC_STG" KBUILD_EXTRA_SYMBOLS="$SOC_SYM $wl/bt/btpower/Module.symvers" modules

	"${MMAKE[@]}" M="$wl/platform" \
		CONFIG_ICNSS2=m CONFIG_ICNSS2_QMI=y CONFIG_CNSS_UTILS=m CONFIG_CNSS_GENL=m \
		CONFIG_WCNSS_MEM_PRE_ALLOC=m CONFIG_CNSS_QMI_SVC=m CONFIG_CNSS_OUT_OF_TREE=y CONFIG_SEC_SS_CNSS_FEATURE_SYSFS=y \
		KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		SOCINCLUDE="-I$SOC_SRC/include -I$SOC_SRC/include/uapi -I$SOC_SRC/arch/arm64/include" \
		KCFLAGS="-I$SOC_SRC/include -I$wl/platform/inc -I$wl/platform/cnss_utils -I$wl/platform/cnss2 -I$wl/platform/icnss2 -I$wl/platform/cnss_prealloc" \
		modules > "$OUT/wlan-platform.build.log" 2>&1

	[ -e "$wl/qcacld-3.0/cmn/qdf" ] || ln -sfn ../qca-wifi-host-cmn "$wl/qcacld-3.0/cmn"
	cat "$SOC_SYM" "$wl/platform/Module.symvers" > "$OUT/wlan-extra.symvers"
	"${MMAKE[@]}" M="$wl/qcacld-3.0" \
		WLAN_ROOT="$wl/qcacld-3.0" WLAN_PROFILE=lahaina_gki_qca6750 MODNAME=wlan BUILD_DIAG_VERSION=y \
		CONFIG_QCA_CLD_WLAN=m DYNAMIC_SINGLE_CHIP=qca6750 CONFIG_WLAN_SAMSUNG_FEATURE=y \
		CONFIG_QCA_WIFI_ISOC=0 CONFIG_QCA_WIFI_2_0=1 QCA_WIFI_FTM_NL80211=y \
		KBUILD_EXTRA_SYMBOLS="$OUT/wlan-extra.symvers" \
		KCFLAGS="-I$SOC_SRC/include -I$wl/platform/inc -I$wl/inc-net -include $wl/qcacld-3.0/configs/kbuild_defines.h -include $wl/qcacld-3.0/configs/config_to_feature.h -include $wl/qcacld-3.0/configs/grep_defines_lahaina.h -Wno-macro-redefined -DWLAN_OPEN_SOURCE -Wno-error=missing-prototypes -Wno-error=unused-variable -Wno-error=unused-but-set-variable" \
		modules > "$OUT/wlan-qcacld.build.log" 2>&1

	local dst="$MODS/wifibt"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$wl/subsys_compat/subsys_compat.ko" "$dst/subsys_compat.ko"
	strip_ko "$wl/bt/btpower/btpower.ko" "$dst/btpower.ko"
	strip_ko "$wl/bt/btfmslim/bt_fm_slim.ko" "$dst/bt_fm_slim.ko"
	strip_ko "$wl/platform/cnss_genl/cnss_nl.ko" "$dst/cnss_nl.ko"
	strip_ko "$wl/platform/cnss_prealloc/cnss_prealloc.ko" "$dst/cnss_prealloc.ko"
	strip_ko "$wl/platform/cnss_utils/cnss_utils.ko" "$dst/cnss_utils.ko"
	strip_ko "$wl/platform/cnss_utils/wlan_firmware_service.ko" "$dst/wlan_firmware_service.ko"
	strip_ko "$wl/platform/icnss2/icnss2.ko" "$dst/icnss2.ko"
	strip_ko "$wl/qcacld-3.0/wlan.ko" "$dst/wlan.ko"
	ls -lh "$dst"
}

step_compat() {
	echo "== [compat] Building frpc-adsprpc + a52sxq_bwcompat + a52sxq_dsp_boot =="
	ensure_soc_staging
	local rpc="$TP/secure/adsprpc"
	local cm="$TP/samsung/compat"
	"${MMAKE[@]}" M="$rpc" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" SOCINCLUDE="$SOC_INC" modules > "$OUT/adsprpc.build.log" 2>&1
	"${MMAKE[@]}" M="$cm/bwcompat" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" modules

	local w="$OUT/tmp-dspboot"
	rm -rf "$w" && mkdir -p "$w"
	cp "$cm/dspboot/a52sxq_dsp_boot.c" "$cm/dspboot/Kbuild" "$w/"
	{
		printf '%s\n' \
			'devices/system/cpu/cpuidle/current_governor qcom-cpu-lpm' \
			'devices/system/cpu/qcom_lpm/parameters/sleep_disabled 0'
		grep -vE '^[[:space:]]*(#|$)' "$cm/configs/a52sxq-walt.conf"
	} > "$w/extra.conf"
	python3 -I - "$w/a52sxq_tunables.h" "$cm/configs/busdcvs.conf" "$w/extra.conf" "$cm/configs/aurora-tune.conf" <<'PYEOF'
import sys
rows = []
for l in [x for f in sys.argv[2:] for x in open(f)]:
    l = l.strip()
    if not l or l.startswith('#'): continue
    p, _, v = l.partition(' '); v = v.strip()
    assert p and v and '"' not in v and '\\' not in v, l
    rows.append('\t{ "/%s", "%s" },' % (p, v) if p.startswith('proc/sys/') else '\t{ "/sys/%s", "%s" },' % (p, v))
open(sys.argv[1], 'w').write('/* generated from busdcvs.conf + LPM + WALT + aurora-tune.conf */\nstatic const struct a52_tunable a52_tunables[] = {\n' + '\n'.join(rows) + '\n};\n')
PYEOF
	echo "ccflags-y += -DA52_TUNABLES -I$TOP" >> "$w/Kbuild"
	python3 -I "$cm/dspboot/mk-walt-source.py" "$w/a52sxq_dsp_boot.c" "$cm/dspboot/a52sxq_walt_guard.inc"
	"${MMAKE[@]}" M="$w" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" modules

	local dst="$MODS/compat"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$rpc/frpc-adsprpc.ko" "$dst/frpc-adsprpc.ko"
	strip_ko "$cm/bwcompat/a52sxq_bwcompat.ko" "$dst/a52sxq_bwcompat.ko"
	strip_ko "$w/a52sxq_dsp_boot.ko" "$dst/a52sxq_dsp_boot.ko"
	ls -lh "$dst"
}

step_power() {
	echo "== [power] Building A73 S2MU106 + SM5451 + sec-battery + USB-PD =="
	local sc_sym="$MODS/touch/sec_core.symvers"
	if [ ! -s "$sc_sym" ]; then
		"${MMAKE[@]}" M="$TP/samsung/sec_core" modules
		sc_sym="$TP/samsung/sec_core/Module.symvers"
	fi
	local cf_sym=""
	if [ -f "$MODS/touch/sec_common_fn.ko" ]; then
		cf_sym="$OUT/sec_common_fn.symvers"
		python3 "$TP/samsung/oneui/ko2symvers.py" "$cf_sym" "$MODS/touch/sec_common_fn.ko"
	fi
	local pw="$TP/samsung/power"
	"${MMAKE[@]}" M="$pw" KBUILD_EXTRA_SYMBOLS="$sc_sym $cf_sym $SOC_SYM" A73=1 modules
	local dst="$MODS/power"
	rm -rf "$dst" && mkdir -p "$dst"
	for pair in \
		sb-core.ko:sb-core.ko \
		src/battery/common/sec_pd.ko:sec_pd.ko \
		sec-battery.ko:sec-battery.ko \
		sec-direct-charger.ko:sec-direct-charger.ko \
		src/switch/switch_class.ko:switch_class.ko \
		src/vbus_notifier/vbus_notifier.ko:vbus_notifier.ko \
		pdic_notifier_module.ko:pdic_notifier_module.ko \
		usb_typec_manager.ko:usb_typec_manager.ko \
		src/usb/typec/manager/if_cb_manager.ko:if_cb_manager.ko \
		src/glue/a52sxq_usb_glue.ko:a52sxq_usb_glue.ko \
		usb_notify_layer.ko:usb_notify_layer.ko \
		src/usb/notify/usb_notifier.ko:usb_notifier.ko \
		src/sec_thermistor/sec_thermistor.ko:sec_thermistor.ko \
		common_muic.ko:common_muic.ko \
		src-a73/muic/common/a73xq/muic_manager.ko:muic_manager.ko \
		mfd_s2mu106.ko:mfd_s2mu106.ko \
		src-a73/battery/charger/s2mu106_charger/s2mu106_pmeter.ko:s2mu106_pmeter.ko \
		src-a73/battery/fuelgauge/s2mu106_fuelgauge/s2mu106_fuelgauge.ko:s2mu106_fuelgauge.ko \
		src-a73/battery/charger/s2mu106_charger/s2mu106_charger.ko:s2mu106_charger.ko \
		muic_s2mu106.ko:muic_s2mu106.ko \
		sm5451-charger.ko:sm5451-charger.ko \
		s2m_pdic_notifier_module.ko:s2m_pdic_notifier_module.ko \
		src-a73/usb/typec/slsi/s2mu106/s2mu106-usbpd.ko:s2mu106-usbpd.ko \
		src-a73/leds/leds-s2mu106.ko:leds-s2mu106.ko \
		src/regulator/s2mpb03/s2mpb03.ko:s2mpb03.ko; do
		strip_ko "$pw/${pair%%:*}" "$dst/${pair##*:}"
	done
	cp "$pw/Module.symvers" "$dst/Module.symvers"
	ls -lh "$dst"
}

step_audio() {
	echo "== [audio] Building Bolero + Q6/ADSP + Cirrus Logic CS35L41 + sec_audio_sysfs =="
	ensure_soc_staging
	local mm="$TP/mm-drivers"
	local mm_sym="$MODS/display/mm-drivers.symvers"
	if [ ! -s "$mm_sym" ]; then
		"${MMAKE[@]}" M="$mm" MM_ROOT="$mm" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
			CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y SOCINCLUDE="$SOC_INC" modules > "$OUT/mm-drivers.build.log" 2>&1
		mm_sym="$mm/Module.symvers"
	fi
	local ak="$TP/audio"
	"${MMAKE[@]}" M="$ak" MODNAME=audio_dlkm AUDIO_ROOT="$ak" KERNEL_SRC="$TOP" \
		CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y \
		KBUILD_EXTRA_SYMBOLS="$SOC_SYM $mm_sym" \
		KCFLAGS="-I$SOC_STG/include -I$SOC_STG/include/uapi -I$mm/msm_ext_display/include" \
		modules > "$OUT/audio.build.log" 2>&1 || true
	local errs
	errs=$(grep -cE '(^| )error:|ERROR: modpost' "$OUT/audio.build.log" || true)
	if [ "$errs" -gt 0 ]; then
		grep -nE '(^| )error:|ERROR: modpost|undefined!' "$OUT/audio.build.log" | head -n 60
		exit 1
	fi
	local dst="$MODS/audio"
	rm -rf "$dst" && mkdir -p "$dst"
	for m in \
		soc/snd_event_dlkm.ko dsp/q6_pdr_dlkm.ko dsp/q6_notifier_dlkm.ko ipc/apr_dlkm.ko \
		dsp/adsp_loader_dlkm.ko dsp/q6_dlkm.ko dsp/codecs/native_dlkm.ko soc/pinctrl_lpi_dlkm.ko \
		soc/swr_dlkm.ko soc/swr_ctrl_dlkm.ko asoc/platform_dlkm.ko asoc/codecs/stub_dlkm.ko \
		asoc/codecs/hdmi_dlkm.ko asoc/codecs/wcd_core_dlkm.ko asoc/codecs/wcd9xxx_dlkm.ko \
		asoc/codecs/mbhc_dlkm.ko asoc/codecs/bolero/bolero_cdc_dlkm.ko \
		asoc/codecs/bolero/va_macro_dlkm.ko asoc/codecs/bolero/rx_macro_dlkm.ko \
		asoc/codecs/bolero/tx_macro_dlkm.ko asoc/codecs/bolero/wsa_macro_dlkm.ko \
		asoc/codecs/wcd938x/wcd938x_slave_dlkm.ko asoc/codecs/wcd938x/wcd938x_dlkm.ko \
		asoc/codecs/wcd937x/wcd937x_slave_dlkm.ko asoc/codecs/wcd937x/wcd937x_dlkm.ko \
		asoc/codecs/wsa883x/wsa883x_dlkm.ko soc/pinctrl_wcd_dlkm.ko \
		asoc/codecs/swr_dmic_dlkm.ko asoc/codecs/swr_haptics_dlkm.ko \
		asoc/codecs/sec_audio/sec_audio_sysfs.ko \
		asoc/codecs/cirrus_a73/snd-soc-wm-adsp.ko \
		asoc/codecs/cirrus_a73/snd-soc-cirrus-amp.ko \
		asoc/codecs/cirrus_a73/snd-soc-cs35l41-i2c.ko \
		asoc/machine_dlkm.ko; do
		strip_ko "$ak/$m" "$dst/$(basename "$m")"
	done
	ls -lh "$dst"
}

step_video() {
	echo "== [video] Building Venus/iris2 msm-vidc.ko =="
	ensure_soc_staging
	"${MMAKE[@]}" M="$TP/video" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		KCFLAGS="$SOC_INC" modules > "$OUT/video.build.log" 2>&1
	local dst="$MODS/video"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$TP/video/msm-vidc.ko" "$dst/msm-vidc.ko"
	ls -lh "$dst"
}

step_fingerprint() {
	echo "== [fingerprint] Building Goodix GW9558X modules =="
	local fp="$TP/samsung/fingerprint/src-a73"
	"${MMAKE[@]}" M="$fp" modules
	local dst="$MODS/fingerprint"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$fp/fingerprint_sysfs.ko" "$dst/fingerprint_sysfs.ko"
	strip_ko "$fp/fingerprint.ko" "$dst/fingerprint.ko"
	ls -lh "$dst"
}

step_modem() {
	echo "== [modem] Building dataipa + datarmnet + modem-guard + drb =="
	ensure_soc_staging
	local dt="$TP/data"
	HOSTCLANG="$CLANG/clang" python3 "$dt/abi-check.py" "$dt/abi54" "$dt/src/dataipa/drivers/platform/msm/include/uapi"
	"${MMAKE[@]}" M="$dt/src" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" \
		SOCINCLUDE="$SOC_INC" CONFIG_ARCH_LAHAINA=y CONFIG_ARCH_YUPIK=y \
		modules > "$OUT/data.build.log" 2>&1
	"${MMAKE[@]}" M="$dt/modem-guard" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" modules
	local drm_sym=""
	if [ -f "$MODS/display/msm_drm.ko" ]; then
		drm_sym="$OUT/msm_drm.symvers"
		python3 "$TP/samsung/oneui/ko2symvers.py" "$drm_sym" "$MODS/display/msm_drm.ko"
	fi
	"${MMAKE[@]}" M="$dt/drb" KBUILD_EXTRA_SYMBOLS="$SOC_SYM $drm_sym" modules
	local dst="$MODS/modem"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$dt/modem-guard/a52_modem_guard.ko" "$dst/a52_modem_guard.ko"
	strip_ko "$dt/drb/dev_ril_bridge.ko" "$dst/dev_ril_bridge.ko"
	for m in rmnet_mem.ko gsim.ko ipam.ko ipanetm.ko rmnet_ctl.ko rmnet_core.ko rmnet_offload.ko rmnet_shs.ko; do
		local found
		found=$(find "$dt/src" -name "$m" | head -n 1)
		strip_ko "$found" "$dst/$m"
	done
	ls -lh "$dst"
}

step_nfc() {
	echo "== [nfc] Building NXP PN547 nfc_sec.ko =="
	local nfc="$TP/samsung/nfc/src-a73"
	"${MMAKE[@]}" M="$nfc" modules
	local dst="$MODS/nfc"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$nfc/nfc_sec.ko" "$dst/nfc_sec.ko"
	ls -lh "$dst"
}

step_sensors() {
	echo "== [sensors] Building adsp_factory_dlkm.ko =="
	local sn="$TP/samsung/sensors/src-a73"
	local vb_sym="$OUT/sec_vibrator.symvers"
	python3 "$TP/samsung/oneui/ko2symvers.py" "$vb_sym" "$MODS/touch/sec_vibrator.ko"
	"${MMAKE[@]}" M="$sn" KBUILD_EXTRA_SYMBOLS="$MODS/power/Module.symvers $vb_sym" modules
	local dst="$MODS/sensors"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$sn/adsp_factory_dlkm.ko" "$dst/adsp_factory_dlkm.ko"
	ls -lh "$dst"
}

step_oneui() {
	echo "== [oneui] Building Samsung OneUI compat modules + ntfs3.ko =="
	local ou="$TP/samsung/oneui"
	local sc_sym="$MODS/touch/sec_core.symvers"
	if [ ! -s "$sc_sym" ]; then
		"${MMAKE[@]}" M="$TP/samsung/sec_core" modules
		sc_sym="$TP/samsung/sec_core/Module.symvers"
	fi
	python3 "$ou/ko2symvers.py" "$OUT/lcd.symvers" "$MODS/display/lcd.ko"

	build_ou_dir() {
		local dir=$1 extra=$2
		"${MMAKE[@]}" M="$dir" KBUILD_EXTRA_SYMBOLS="$extra" modules
		for k in "$dir"/*.ko; do
			local bn
			bn=$(basename "$k")
			strip_ko "$k" "$MODS/oneui/$bn"
			"$CLANG/llvm-objcopy" --remove-section=.BTF --remove-section=.BTF.base "$MODS/oneui/$bn" 2>/dev/null || true
		done
	}

	rm -rf "$MODS/oneui" && mkdir -p "$MODS/oneui"
	build_ou_dir "$ou/cpufreq_limit" "$SOC_SYM $sc_sym"
	local cpu_sym="$ou/cpufreq_limit/Module.symvers"
	for d in argos input_booster freecess blk_sec_stats ufs_sec sd_ioerror mm_boost lpm vrr_state sdp sdfat-alias hid_samsung; do
		build_ou_dir "$ou/$d" "$SOC_SYM $sc_sym $cpu_sym $OUT/lcd.symvers"
	done

	local nt="$OUT/tmp-ntfs3"
	rm -rf "$nt" && mkdir -p "$nt/lib"
	cp "$TOP/fs/ntfs3"/*.c "$TOP/fs/ntfs3"/*.h "$nt/"
	cp "$TOP/fs/ntfs3/lib"/*.c "$TOP/fs/ntfs3/lib"/*.h "$nt/lib/"
	cp "$ou/ntfs3/Kbuild.src" "$nt/Kbuild"
	build_ou_dir "$nt" ""

	local ex="$OUT/tmp-exfat"
	python3 "$ou/exfat/mk-exfat-aurora.py" "$TOP/fs/exfat" "$ex" "$ou/exfat/Kbuild.src"
	build_ou_dir "$ex" ""

	local zs_ko
	zs_ko=$(ls -1 "$DIST/lib/modules"/*/kernel/mm/zsmalloc.ko 2>/dev/null | head -n 1)
	[ -n "$zs_ko" ] || zs_ko=$(ls -1 "$DIST/lib/modules"/*/updates/mm/zsmalloc.ko | head -n 1)
	python3 "$ou/ko2symvers.py" "$OUT/zsmalloc.symvers" "$zs_ko"
	local zr="$OUT/tmp-zram"
	python3 "$ou/zram/mk-zram-aurora.py" "$TOP/drivers/block/zram" "$zr" "$ou/zram/Kbuild.src"
	build_ou_dir "$zr" "$OUT/zsmalloc.symvers"
	ls -lh "$MODS/oneui"
}

step_camera() {
	echo "== [camera] Building Spectra 6.12 camera.ko + i2c-gpio.ko =="
	local ion_sym="$MODS/secure/ioncompat.symvers"
	if [ ! -s "$ion_sym" ]; then
		ensure_soc_staging
		"${MMAKE[@]}" M="$TP/secure/ioncompat" KBUILD_EXTRA_SYMBOLS="$SOC_SYM" SOCINCLUDE="$SOC_INC" modules
		ion_sym="$TP/secure/ioncompat/Module.symvers"
	fi
	local fled_sym="$MODS/power/Module.symvers"
	if [ ! -s "$fled_sym" ]; then
		python3 "$TP/samsung/oneui/ko2symvers.py" "$OUT/fled.symvers" "$MODS/power/leds-s2mu106.ko"
		fled_sym="$OUT/fled.symvers"
	fi
	"${MMAKE[@]}" M="$TP/camera/drivers" \
		KBUILD_EXTRA_SYMBOLS="$SOC_SYM $ion_sym $fled_sym" \
		CAM_CONF=a73xq_camera_conf.h \
		CONFIG_SPECTRA_CAMERA=m CONFIG_SPECTRA_ISP=y CONFIG_SPECTRA_SENSOR=y CONFIG_SPECTRA_ICP=y \
		CONFIG_SPECTRA_JPEG=y CONFIG_SPECTRA_LRME=y \
		CONFIG_CAMERA_FRAME_CNT_DBG=y CONFIG_SAMSUNG_OIS_MCU_STM32=y \
		CONFIG_QCOM_CX_IPEAK= CONFIG_QCOM_BUS_SCALING= CONFIG_MSM_GLOBAL_SYNX= CONFIG_LEDS_QPNP_FLASH_V2= \
		modules > "$OUT/camera.build.log" 2>&1

	local w="$OUT/tmp-i2c-gpio"
	rm -rf "$w" && mkdir -p "$w"
	cp "$TOP/drivers/i2c/busses/i2c-gpio.c" "$w/"
	if grep -qw 'i2c_bit_add_numbered_bus' "$LAH/Module.symvers"; then
		echo 'obj-m := i2c-gpio.o' > "$w/Kbuild"
	else
		cp "$TOP/drivers/i2c/algos/i2c-algo-bit.c" "$w/"
		echo 'obj-m := i2c-algo-bit.o i2c-gpio.o' > "$w/Kbuild"
	fi
	"${MMAKE[@]}" M="$w" modules

	local dst="$MODS/camera"
	rm -rf "$dst" && mkdir -p "$dst"
	strip_ko "$TP/camera/drivers/camera.ko" "$dst/camera.ko"
	for k in "$w"/*.ko; do
		strip_ko "$k" "$dst/$(basename "$k")"
	done
	ls -lh "$dst"
}

step_modules() {
	step_secure
	step_display
	step_touch
	step_wifibt
	step_compat
	step_power
	step_audio
	step_video
	step_fingerprint
	step_modem
	step_nfc
	step_sensors
	step_oneui
	step_camera
}

step_zip() {
	FLAVOR="$FLAVOR" "$TOP/scripts/aurora/package-zip.sh" "$BUILD_NAME" "$TOP/out-aurora"
}

for step in "${@:-all}"; do
	case "$step" in
		all)
			step_gki; step_config; step_soc; step_dtbs; step_collect
			step_modules; step_zip ;;
		gki|config|soc|dtbs|collect|hydrate|secure|display|touch|wifibt|compat|power|audio|video|fingerprint|modem|nfc|sensors|oneui|camera|modules|zip)
			"step_$step" ;;
		*)
			echo "Unknown step: $step" >&2; exit 2 ;;
	esac
done
