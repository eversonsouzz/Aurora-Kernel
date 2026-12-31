#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Aurora Kernel (Linux 6.12) TWRP packager for Samsung Galaxy A73 5G (SM-A736B / a73xq)
#
# Supports:
#   FLAVOR=oneui (default)  Direct TWRP zip (boot.img + vendor_boot.img + dtbo.img) for One UI
#   FLAVOR=aosp             Direct TWRP zip (boot.img + vendor_boot.img + dtbo.img) for AOSP/LineageOS
#                           with AOSP ext4/f2fs/erofs no-AVB fstab.qcom in vendor_boot ramdisk
#
# Usage:
#   FLAVOR=oneui ./scripts/aurora/package-zip.sh [name] [out_dir]
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
TOP=$(cd "$HERE/../.." && pwd)
OUT_ROOT=$TOP/out
DIST=${DIST:-$OUT_ROOT/dist}
MODS=${MODS:-$OUT_ROOT/modules}
DTS_DIR=$TOP/arch/arm64/boot/dts/samsung/a73xq
AKD=$HERE/a73boot
UFDT_CHECK=$HERE/ufdt-host/check.sh

FLAVOR=${FLAVOR:-oneui}
PROCA_MAGIC=${PROCA_MAGIC:-1}
SHM_BRIDGE_OFF=${SHM_BRIDGE_OFF:-1}
ICE_RAW=${ICE_RAW:-1}
GPU_BUSY_UP=${GPU_BUSY_UP:-75}
NAME=${1:-aurora-v2.1}
OUT=${2:-$TOP/out-aurora}

die() { printf "package-zip: %b\n" "$*" >&2; exit 1; }

for req in "$DIST/Image" "$DIST/System.map" "$DIST/dtb/yupik.dtb" "$DIST/first-stage.a73xq.list"; do
	[ -f "$req" ] || die "missing $req (run ./build.sh gki config soc dtbs collect first)"
done
for tool in cpp dtc fdtoverlay fdtget fdtput cpio lz4 depmod modinfo od python3; do
	command -v "$tool" >/dev/null 2>&1 || die "missing required host tool: $tool"
done

# Verify COMMAND_LINE_SIZE=4096 in System.map (A73 ABL appends ~3.2 KiB cmdline)
CLS=$(python3 -I - "$DIST/System.map" <<'PY'
import sys
lines = open(sys.argv[1]).read().splitlines()
for i, l in enumerate(lines):
    parts = l.split()
    if len(parts) >= 3 and parts[2] == "boot_command_line" and i + 1 < len(lines):
        nxt = lines[i + 1].split()
        print(int(nxt[0], 16) - int(parts[0], 16))
        break
PY
)
[ -n "$CLS" ] && [ "$CLS" -ge 4096 ] || die "boot_command_line size is ${CLS:-?} (< 4096)"
echo "== kernel check: boot_command_line=$CLS bytes (>= 4096), FLAVOR=$FLAVOR"

echo "== building static a73boot (arm64 + host)"
"$AKD/build.sh" > /dev/null
AKH=$AKD/out/a73boot-host
AKA=$AKD/out/a73boot-arm64

ST=$(mktemp -d "${TMPDIR:-/tmp}/aurora-a73.XXXXXX")
trap 'rm -rf "$ST"' EXIT

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

Z1=$ST/z1
K=$Z1/kernel
mkdir -p "$K"

# ---------------------------------------------------------------- 1. Kernel Image
cp "$DIST/Image" "$K/Image"
if [ "$PROCA_MAGIC" = 1 ]; then
	[ "$(od -An -tx1 -j40 -N4 "$K/Image" | tr -d ' \n')" = 00000000 ] || die "PROCA_MAGIC=1: Image header 0x28 is not zero"
	printf '\xef\xec\xef\xec' | dd of="$K/Image" bs=1 seek=40 conv=notrunc status=none
	[ "$(od -An -tx1 -j40 -N4 "$K/Image" | tr -d ' \n')" = efecefec ] || die "PROCA_MAGIC=1: header patch failed"
	echo "== kernel Image: PROCA header magic 0xecefecef written at offset 0x28"
fi
KREL=$(ls "$DIST/lib/modules" | head -n 1)
[ -n "$KREL" ] || die "cannot determine kernel release under $DIST/lib/modules"
KVER=${KREL%%-*}
GIT_REV=$(git -C "$TOP" rev-parse --short=8 HEAD 2>/dev/null || echo "nogit")
REL_TAG="${NAME#aurora-}"
REL_TAG="${REL_TAG%-ksu}"
BASE_VER="${REL_TAG%-kmi*}"
KMI_GEN=""
for cf in "$TOP/build.config.constants" "$TOP/bazel/constants.scl"; do
	[ -f "$cf" ] || continue
	KMI_GEN=$(sed -n 's/^KMI_GENERATION=\([0-9][0-9]*\).*/\1/p' "$cf" | head -n 1)
	[ -n "$KMI_GEN" ] && break
done
KMI_GEN=${KMI_GEN:-7}
BUILD_NUM=${BUILD_NUM:-${GITHUB_RUN_NUMBER:-1}}
# Stock GKI style with KMI generation and dynamic CI build number
# (e.g. 6.12.97-android16-7-Aurora-v2.1-g<hash>-4k, #115 SMP PREEMPT ...).
UTS_REL="${KVER}-android16-${KMI_GEN}-Aurora-${BASE_VER}-g${GIT_REV}-4k"
UTS_VER="#${BUILD_NUM} SMP PREEMPT $(LC_ALL=C date -u '+%a %b %d %H:%M:%S UTC %Y')"
echo "== kernel release: $KREL -> stamped uname -r: $UTS_REL ($UTS_VER)"

# Stamp init_uts_ns.name.{release,version} in the staged Image so uname -r,
# /proc/version, Settings -> About Phone, and KernelSU Manager display the exact
# release, flavor, and git commit hash without invalidating the cached GKI Image.
python3 -I - "$K/Image" "$KREL" "$UTS_REL" "$UTS_VER" "$BASE_VER" <<'PY'
import re, sys

img_path, krel, uts_rel, uts_ver, base_ver = sys.argv[1:6]
rel_b = uts_rel.encode("ascii")
ver_b = uts_ver.encode("ascii")
if len(rel_b) > 64 or len(ver_b) > 64:
    sys.exit(f"ERROR: UTS string exceeds 64-byte limit: rel={len(rel_b)} ver={len(ver_b)}")

data = bytearray(open(img_path, "rb").read())
pat = b"Linux" + b"\x00" * 60 + b"(none)" + b"\x00" * 59
krel_b = krel.encode("ascii")
patched = 0
pos = 0
while True:
    i = data.find(pat, pos)
    if i == -1:
        break
    rel_slot = data[i + 130 : i + 195].split(b"\x00", 1)[0]
    mach_slot = data[i + 260 : i + 325].split(b"\x00", 1)[0]
    if rel_slot == krel_b and mach_slot == b"aarch64":
        data[i + 130 : i + 195] = rel_b + b"\x00" * (65 - len(rel_b))
        data[i + 195 : i + 260] = ver_b + b"\x00" * (65 - len(ver_b))
        patched += 1
    pos = i + 1

if patched == 0:
    sys.exit(f"ERROR: failed to locate init_uts_ns ({krel}) in {img_path}")

# Also refresh exact-length Aurora@Aurora-vX.Y host tags in cached Image banners
host_new = f"Aurora@Aurora-{base_ver})".encode("ascii")
for m in re.finditer(rb"Aurora@Aurora-v[0-9]+\.[0-9]+\)", data):
    if m.end() - m.start() == len(host_new):
        data[m.start() : m.end()] = host_new

open(img_path, "wb").write(data)
print(f"  stamped {patched} init_uts_ns block(s): {uts_rel} ({uts_ver})")
PY

# ---------------------------------------------------------------- 2. Merged A73 DTB
echo "== building vendor_boot.dtb (yupik.dtb + full A73 6.12 hardware tree)"
DT_INC_FLAGS=()
for inc in \
	"$OUT_ROOT/sdk/soc-include" \
	"$OUT_ROOT/sdk/kernel-include" \
	"$TOP/techpack/qcom-soc/include" \
	"$TOP/include"; do
	[ -d "$inc/dt-bindings" ] && DT_INC_FLAGS+=("-I$inc")
done
[ "${#DT_INC_FLAGS[@]}" -gt 0 ] || die "no dt-bindings include directory found"

compile_dtbo() {
	local nm=$1 body=$2; shift 2
	{
		echo '/dts-v1/; /plugin/;'
		for h in "$@"; do echo "#include <dt-bindings/$h>"; done
		echo "#include \"$body\""
	} > "$ST/$nm.wrap.dts"
	cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp -P \
		"${DT_INC_FLAGS[@]}" -I"$DTS_DIR" "$ST/$nm.wrap.dts" > "$ST/$nm.pp.dts"
	dtc -q -@ -I dts -O dtb -o "$ST/$nm.dtbo" "$ST/$nm.pp.dts"
}

dtc -q -@ -I dts -O dtb -o "$ST/a73xq-bringup.dtbo" "$DTS_DIR/a73xq-bringup-overlay.dts"
compile_dtbo a73xq-gpu "$DTS_DIR/a73xq-gpu.dtsi" \
	clock/qcom,gcc-sc7280.h clock/qcom,gpucc-sc7280.h interconnect/qcom,yupik.h \
	interrupt-controller/arm-gic.h regulator/qcom,rpmh-regulator-levels.h
compile_dtbo a73xq-video "$DTS_DIR/a73xq-video.dtsi"
compile_dtbo a73xq-fastrpc "$DTS_DIR/a73xq-fastrpc.dtsi"
compile_dtbo a73xq-display-sde "$DTS_DIR/a73xq-display-sde.dtsi"
compile_dtbo a73xq-display-panels "$DTS_DIR/a73xq-display-panels.dtsi"
compile_dtbo a73xq-display-panel-clks "$DTS_DIR/a73xq-display-panel-clks.dtsi"
compile_dtbo a73xq-touch "$DTS_DIR/a73xq-touch.dtsi"
compile_dtbo a73xq-power "$DTS_DIR/a73xq-power.dtsi"
compile_dtbo a73xq-vibrator "$DTS_DIR/a73xq-vibrator.dtsi"
compile_dtbo a73xq-fingerprint "$DTS_DIR/a73xq-fingerprint.dtsi"
compile_dtbo a73xq-ipa "$DTS_DIR/a73xq-ipa.dtsi"
compile_dtbo a73xq-nfc "$DTS_DIR/a73xq-nfc.dtsi"
compile_dtbo a73xq-argos "$DTS_DIR/a73xq-argos.dtsi"
compile_dtbo a73xq-camera "$DTS_DIR/a73xq-camera.dtsi"
compile_dtbo a73xq-wifibt "$DTS_DIR/a73xq-wifibt.dtsi"

{
	echo '/dts-v1/; /plugin/;'
	echo "#include \"$DTS_DIR/dts/yupik-audio.dtsi\""
	echo "#include \"$DTS_DIR/a73xq-audio.dtsi\""
} > "$ST/a73xq-audio.wrap.dts"
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp -P \
	-I"$DTS_DIR/inc" -I"$DTS_DIR" "${DT_INC_FLAGS[@]}" "$ST/a73xq-audio.wrap.dts" > "$ST/a73xq-audio.pp.dts"
dtc -q -@ -I dts -O dtb -o "$ST/a73xq-audio.dtbo" "$ST/a73xq-audio.pp.dts"

fdtoverlay -i "$DIST/dtb/yupik.dtb" -o "$ST/stage1.dtb" \
	"$ST/a73xq-bringup.dtbo" "$ST/a73xq-gpu.dtbo" "$ST/a73xq-video.dtbo" "$ST/a73xq-display-sde.dtbo" \
	"$ST/a73xq-touch.dtbo" "$ST/a73xq-vibrator.dtbo" "$ST/a73xq-wifibt.dtbo" \
	"$ST/a73xq-ipa.dtbo" "$ST/a73xq-nfc.dtbo" "$ST/a73xq-argos.dtbo"
fdtoverlay -i "$ST/stage1.dtb" -o "$ST/stage2.dtb" \
	"$ST/a73xq-display-panels.dtbo" "$ST/a73xq-power.dtbo" "$ST/a73xq-audio.dtbo" \
	"$ST/a73xq-fastrpc.dtbo" "$ST/a73xq-fingerprint.dtbo" "$ST/a73xq-camera.dtbo"
fdtoverlay -i "$ST/stage2.dtb" -o "$K/vendor_boot.dtb" "$ST/a73xq-display-panel-clks.dtbo"

# Modem / IPA DT enablement
MSS_NODE=$(fdtget "$K/vendor_boot.dtb" /__symbols__ modem_pas)
fdtput -t s "$K/vendor_boot.dtb" "$MSS_NODE" status okay
if fdtget "$K/vendor_boot.dtb" /soc/qcom,memshare/qcom,client_4 qcom,client-id >/dev/null 2>&1; then
	fdtput -t s "$K/vendor_boot.dtb" /soc/qcom,memshare/qcom,client_4 status disabled
fi
"$HERE/ipa-iova-fix.sh" "$K/vendor_boot.dtb"

# Disable Qualcomm dummy pmic_glink battery_charger so Samsung sec-battery owns power_supply/battery
fdtput -t s "$K/vendor_boot.dtb" /soc/qcom,pmic_glink/qcom,battery_charger status disabled

# Bolero SoundWire masters are hardware v1.6 on yupik/SM7325
BOLERO_NODE=/soc/qcom,msm-audio-apr/qcom,q6core-audio/bolero-cdc
for swr_m in rx-macro@3200000/rx_swr_master tx-macro@3220000/tx_swr_master wsa-macro@3240000/wsa_swr_master; do
	fdtput -t x "$K/vendor_boot.dtb" "$BOLERO_NODE/$swr_m" qcom,swr-master-version 0x01060000
done

# BT UART SE7 RX bias-pull-down
BT_RX_PIN=/soc/pinctrl@f000000/qupv3_se7_4uart_pins/qupv3_se7_default_rx/config
fdtput -d "$K/vendor_boot.dtb" "$BT_RX_PIN" bias-pull-up 2>/dev/null || true
fdtput "$K/vendor_boot.dtb" "$BT_RX_PIN" bias-pull-down

# Bus-DCVS / L3 EPSS / SCMI AP-mode / thermal / SD-CD fixups
A73_L3_FLOOR=1 "$HERE/dt-fix.sh" "$K/vendor_boot.dtb"

# In-kernel ADSP + CDSP + WALT/LPM/bus_dcvs tunables helper
fdtput -c "$K/vendor_boot.dtb" /soc/a73xq-dsp-boot
fdtput -t s "$K/vendor_boot.dtb" /soc/a73xq-dsp-boot compatible "a73xq,dsp-boot"
fdtput -t x "$K/vendor_boot.dtb" /soc/a73xq-dsp-boot qcom,adsp-rproc "$(fdtget -t x "$K/vendor_boot.dtb" /soc/remoteproc-adsp@3700000 phandle)"
fdtput -t x "$K/vendor_boot.dtb" /soc/a73xq-dsp-boot qcom,cdsp-rproc "$(fdtget -t x "$K/vendor_boot.dtb" /soc/remoteproc-cdsp@a300000 phandle)"

fdtput -t x "$K/vendor_boot.dtb" / qcom,msm-id 0x1db 0x10000 0x203 0x10000
fdtput -t x "$K/vendor_boot.dtb" / qcom,board-id 0x0 0x0
fdtput -t s "$K/vendor_boot.dtb" / model "Samsung A73XQ PROJECT (Aurora Kernel $NAME [$FLAVOR] - Linux 6.12)"

DTB_BOOTARGS="android_arch_task_struct_size=512 rcupdate.rcu_expedited=1 rcu_nocbs=0-7 kpti=0 arm64.nosme sysctl.kernel.sched_pelt_multiplier=4 sysctl.net.core.default_qdisc=fq no-steal-acc irqaffinity=0-1 kasan=off cgroup_disable=pressure restrict_cma_redirect=false fw_devlink.sync_state=timeout deferred_probe_timeout=30"
fdtput -c "$K/vendor_boot.dtb" /chosen 2>/dev/null || true
fdtput -t s "$K/vendor_boot.dtb" /chosen bootargs "$DTB_BOOTARGS"

DTB_SZ=$(stat -c %s "$K/vendor_boot.dtb")
[ "$DTB_SZ" -lt $((0x201000)) ] || die "vendor_boot.dtb too large ($DTB_SZ >= 0x201000)"
echo "  vendor_boot.dtb: $DTB_SZ bytes"

# ---------------------------------------------------------------- 3. Padded A73 DTBO + ABL libufdt check
echo "== building dtbo.raw (dtc -@ -p 65536)"
sed "s|@MARKER@|a73-$NAME-$FLAVOR|" "$DTS_DIR/a73xq-realboot-dtbo.dts" > "$ST/dtbo.dts"
dtc -q -@ -p 65536 -I dts -O dtb -o "$ST/a73xq-realboot.dtbo" "$ST/dtbo.dts"
fdtoverlay -i "$K/vendor_boot.dtb" -o "$ST/merged-by-abl.dtb" "$ST/a73xq-realboot.dtbo"
MERGED_SZ=$(stat -c %s "$ST/merged-by-abl.dtb")
[ "$MERGED_SZ" -lt $((0x201000)) ] || die "merged dtb too large ($MERGED_SZ >= 0x201000)"

echo "== verifying ABL libufdt merge slack (ufdt-host)"
"$UFDT_CHECK" "$K/vendor_boot.dtb" "$ST/a73xq-realboot.dtbo" 16384

python3 -I - "$ST/a73xq-realboot.dtbo" "$K/dtbo.raw" <<'PY'
import struct, sys
dtbo = open(sys.argv[1], "rb").read()
page = 4096
hdr_sz = 32
ent_sz = 32
off = hdr_sz + ent_sz
total = off + len(dtbo)
hdr = struct.pack(">8I", 0xd7b7ab1e, total, hdr_sz, ent_sz, 1, hdr_sz, page, 0)
ent = struct.pack(">8I", len(dtbo), off, 0, 0, 0, 0, 0, 0)
blob = hdr + ent + dtbo
pad = (-len(blob)) % page
open(sys.argv[2], "wb").write(blob + b"\x00" * pad)
PY
"$AKH" info "$K/dtbo.raw" | grep -qx 'type=dtbo' || die "a73boot rejected dtbo.raw"
echo "  dtbo.raw: $(stat -c %s "$K/dtbo.raw") bytes"

# ---------------------------------------------------------------- 4. Vendor cmdline
VER_NUM="${NAME#aurora-v}"
# AOSP/LOS24 (API 37): Samsung ABL appends an empty "androidboot.verifiedbootstate=" when vbmeta
# is disabled, causing init's AvbHandle::IsDeviceUnlocked() to return false and unmount
# /debug_ramdisk before PropertyInit() can load /adb_debug.prop (ro.bpf.kver_override=6.12.81).
# Because GetKernelCmdline() takes the first occurrence, placing androidboot.verifiedbootstate=orange
# in vendor_boot cmdline enables /debug_ramdisk/adb_debug.prop so LOS24's product.prop
# (ro.bpf.kver_override=5.10.239) is overridden and netd1shot getsockoptTest() does not abort.
AOSP_AVB_CMDLINE=""
[ "$FLAVOR" = "aosp" ] && AOSP_AVB_CMDLINE=" androidboot.verifiedbootstate=orange"
cat > "$K/vendor-cmdline.txt" <<EOF
console=null androidboot.hardware=qcom androidboot.memcg=1 androidboot.usbcontroller=a600000.dwc3 loop.max_part=7 firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image iptable_raw.raw_before_defrag=1 ip6table_raw.raw_before_defrag=1 printk.devkmsg=on log_buf_len=1M clk_ignore_unused pd_ignore_unused regulator_ignore_unused androidboot.a73xq.k612vb=1 androidboot.a73xq.k612phase=8 androidboot.aurora.version=${VER_NUM} androidboot.aurora.flavor=${FLAVOR} androidboot.first_stage_console=2${AOSP_AVB_CMDLINE}
EOF

# ---------------------------------------------------------------- 5. First-stage modules ramdisk fragment
echo "== assembling first-stage modules fragment (vendor-ramdisk-a73.cpio.lz4)"
RD=$ST/rd
LM=$RD/lib/modules
mkdir -p "$LM"

printf 'a73xq-k612-%s-%s\n' "$NAME" "$FLAVOR" > "$RD/a73xq-k612.fragment"
: > "$RD/force_debuggable"
printf '# Aurora 6.12: loaded by init after build.prop (unlocked bootloader)\nro.bpf.kver_override=%s\n' "$KVER" > "$RD/adb_debug.prop"

python3 -I - "$DIST" "$KREL" "$LM" "$MODS" "$FLAVOR" <<'PY'
import os, shutil, subprocess, sys

dist, krel, lm, mods, flavor = sys.argv[1:6]
modroot = os.path.join(dist, "lib", "modules", krel)

dep = {}
relpath = {}
with open(os.path.join(modroot, "modules.dep")) as f:
    for line in f:
        line = line.strip()
        if not line or ":" not in line:
            continue
        k, v = line.split(":", 1)
        name = os.path.basename(k)
        relpath[name] = k
        dep[name] = [os.path.basename(x) for x in v.split()]

BLOCK = {
    "qcom-dload-mode.ko", "gh_virt_wdt.ko", "qcom_wdt_core.ko",
    "tz_log_dlkm.ko", "qrng_dlkm.ko", "qcrypto-msm_dlkm.ko",
    "smmu_proxy_dlkm.ko", "phy-msm-ssusb-qmp.ko", "qcom_edac.ko",
}

seeds = []
with open(os.path.join(dist, "first-stage.a73xq.list")) as f:
    for line in f:
        s = os.path.basename(line.strip())
        if s.endswith(".ko") and s not in BLOCK:
            seeds.append(s)

if "qcom-cpufreq-hw.ko" not in seeds and "qcom-cpufreq-hw.ko" in relpath:
    if "sched-walt.ko" in seeds:
        seeds.insert(seeds.index("sched-walt.ko"), "qcom-cpufreq-hw.ko")
    else:
        seeds.append("qcom-cpufreq-hw.ko")

for extra in ("eud.ko", "phy-generic.ko", "qcom-reboot-reason.ko", "rtc-pm8xxx.ko", "zsmalloc.ko", "zram.ko"):
    if extra not in relpath:
        sys.exit(f"ERROR: required dist module missing: {extra}")
    if extra not in seeds and extra not in BLOCK:
        seeds.append(extra)

# Prefer the matched in-tree GKI 6.12 zsmalloc.ko + zram.ko pair
# (CONFIG_ZRAM_MULTI_COMP + ZRAM_WRITEBACK + ZRAM_ANDROID_IOCTL) over the older
# qcom-soc updates/ copies built without Multi-zRAM / Writeback.
gki_zsmalloc = "kernel/mm/zsmalloc.ko"
gki_zram = "kernel/drivers/block/zram/zram.ko"
if (os.path.exists(os.path.join(modroot, gki_zsmalloc)) and
        os.path.exists(os.path.join(modroot, gki_zram))):
    relpath["zsmalloc.ko"] = gki_zsmalloc
    relpath["zram.ko"] = gki_zram
    print(f"  using GKI 6.12 zsmalloc.ko + zram.ko ({gki_zram}) with Multi-zRAM + Writeback")

order = []
seen = set()
srcpath = {}

def visit_dist(m):
    if m in seen or m in BLOCK:
        return
    if m not in relpath:
        sys.exit(f"ERROR: dist module not found in modules.dep: {m}")
    seen.add(m)
    for d in dep.get(m, []):
        visit_dist(d)
    order.append(m)
    srcpath[m] = os.path.join(modroot, relpath[m])

for s in seeds:
    visit_dist(s)

oot_zram = os.path.join(mods, "oneui", "zram.ko")
if os.path.isfile(oot_zram) and os.path.getsize(oot_zram) > 0:
    vm = subprocess.run(["modinfo", "-F", "vermagic", oot_zram], stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
    if not vm.startswith(krel + " "):
        sys.exit(f"ERROR: oot zram.ko vermagic mismatch: got {vm!r}, expected prefix '{krel} '")
    srcpath["zram.ko"] = oot_zram
    print(f"  using Aurora Auto-Multi-zRAM zram.ko ({oot_zram})")

SUBDIRS = ["secure", "display", "touch", "wifibt", "compat", "power", "audio",
           "video", "fingerprint", "modem", "nfc", "sensors", "oneui", "camera"]

def find_oot_ko(fname):
    for sd in SUBDIRS:
        p = os.path.join(mods, sd, fname)
        if os.path.isfile(p) and os.path.getsize(p) > 0:
            return p
    sys.exit(f"ERROR: missing out-of-tree module {fname} under {mods}")

def modinfo_field(path, field):
    r = subprocess.run(["modinfo", "-F", field, path], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, check=True)
    return [line.strip() for line in r.stdout.splitlines() if line.strip()]

name_to_file = {}
def register_name(fname, path):
    names = modinfo_field(path, "name")
    mname = (names[0] if names else os.path.splitext(fname)[0]).replace("-", "_")
    name_to_file[mname] = fname
    name_to_file[os.path.splitext(fname)[0].replace("-", "_")] = fname

for m in order:
    register_name(m, srcpath[m])

ONEUI_ONLY = {
    "sec_argos.ko", "input_booster.ko", "freecess.ko",
    "a73xq_vrr_state.ko", "sdp_dek.ko",
}

EXTRA_STAGES = [
    ("dist", "si_core_module.ko"), ("oot", "ioncompat.ko"), ("oot", "qseecom_dlkm.ko"),
    ("oot", "smcinvoke_dlkm.ko"), ("dist", "sps_drv.ko"), ("oot", "qce50_dlkm.ko"), ("oot", "qcedev-mod_dlkm.ko"),
    ("dist", "dispcc-sc7280.ko"), ("dist", "refgen.ko"), ("dist", "qmi_helpers.ko"),
    ("dist", "qcom_pdr_msg.ko"), ("dist", "qcom_smd.ko"), ("dist", "qcom_glink.ko"),
    ("dist", "qcom_glink_smem.ko"), ("dist", "rproc_qcom_common.ko"), ("dist", "pdr_interface.ko"),
    ("dist", "qti_pmic_glink.ko"), ("dist", "altmode-glink.ko"), ("dist", "fsa4480_i2c.ko"),
    ("dist", "drm_display_helper.ko"), ("dist", "panel_event_notifier.ko"), ("dist", "qcom_va_minidump.ko"),
    ("oot", "lcd.ko"), ("oot", "sec_panel_notifier_v2.ko"), ("oot", "msm_ext_display.ko"),
    ("oot", "msm_drm.ko"), ("oot", "qfprom-sys.ko"),
    ("dist", "gpucc-sc7280.ko"), ("dist", "qcom-dcvs.ko"), ("dist", "msm_sysstats.ko"),
    ("dist", "msm_performance.ko"), ("dist", "governor_msm_adreno_tz.ko"), ("dist", "governor_gpubw_mon.ko"),
    ("oot", "msm_kgsl.ko"),
    ("dist", "videocc-sc7280.ko"), ("oot", "msm-vidc.ko"),
    ("dist", "qcom_llcc_pmu.ko"), ("dist", "qcom_scmi_client.ko"), ("dist", "qcom-pmu-lib.ko"),
    ("dist", "bwmon.ko"), ("dist", "memlat.ko"), ("oot", "a73xq_bwcompat.ko"),
    ("dist", "thermal_pause.ko"), ("dist", "cpu_hotplug.ko"), ("dist", "qti_cpufreq_cdev.ko"),
    ("dist", "cpu_voltage_cooling.ko"), ("dist", "qti_devfreq_cdev.ko"), ("dist", "qcom-spmi-temp-alarm.ko"),
    ("dist", "bcl_pmic5.ko"), ("dist", "qti_qmi_cdev.ko"), ("dist", "qcom_lpm.ko"), ("dist", "qcom_stats.ko"),
    ("dist", "msm_gpi.ko"), ("dist", "i2c-msm-geni.ko"),
    *( [("oot", "i2c-algo-bit.ko")] if os.path.isfile(os.path.join(mods, "camera", "i2c-algo-bit.ko")) else [] ),
    ("oot", "i2c-gpio.ko"),
    ("oot", "nfc_sec.ko"),
    ("oot", "sec_core.ko"), ("oot", "sec_tsp_log.ko"), ("oot", "sec_input_notifier.ko"),
    ("oot", "sec_cmd.ko"), ("oot", "sec_secure_touch.ko"), ("oot", "sec_common_fn.ko"),
    ("oot", "sec_tclm_v2.ko"), ("oot", "sec_tsp_dumpkey.ko"), ("oot", "synaptics_ts.ko"),
    ("dist", "qcom-vadc-common.ko"), ("dist", "qcom-spmi-adc5.ko"), ("dist", "hwmon.ko"),
    ("oot", "a73xq_usb_glue.ko"), ("oot", "if_cb_manager.ko"), ("oot", "switch_class.ko"),
    ("oot", "usb_notify_layer.ko"), ("oot", "vbus_notifier.ko"), ("oot", "sb-core.ko"),
    ("oot", "sec_pd.ko"), ("oot", "common_muic.ko"), ("oot", "pdic_notifier_module.ko"),
    ("oot", "usb_typec_manager.ko"), ("oot", "muic_manager.ko"), ("oot", "s2m_pdic_notifier_module.ko"),
    ("oot", "mfd_s2mu106.ko"), ("oot", "s2mu106_pmeter.ko"), ("oot", "muic_s2mu106.ko"),
    ("oot", "sec-battery.ko"), ("oot", "s2mu106_fuelgauge.ko"), ("oot", "leds-s2mu106.ko"),
    ("oot", "s2mu106_charger.ko"), ("oot", "s2mpb03.ko"), ("oot", "sm5451-charger.ko"),
    ("oot", "sec-direct-charger.ko"), ("oot", "usb_notifier.ko"), ("oot", "s2mu106-usbpd.ko"),
    ("oot", "sec_thermistor.ko"),
    ("oot", "sec_vibrator.ko"), ("oot", "dc_vibrator.ko"),
    ("oot", "adsp_factory_dlkm.ko"),
    ("oot", "cpufreq_limit.ko"), ("oot", "sec_argos.ko"), ("oot", "input_booster.ko"),
    ("oot", "freecess.ko"), ("oot", "blk_sec_stats.ko"), ("oot", "ufs_sec_sysfs.ko"),
    ("oot", "a73xq_sd_ioerror.ko"), ("oot", "a73xq_mm_boost.ko"), ("oot", "a73xq_lpm_nodes.ko"),
    ("oot", "a73xq_vrr_state.ko"), ("oot", "sdp_dek.ko"), ("oot", "exfat_aurora.ko"), ("oot", "sdfat.ko"),
    ("oot", "hid-samsung.ko"), ("oot", "ntfs3.ko"),
    ("dist", "camcc-sc7280.ko"), ("oot", "camera.ko"),
    ("oot", "fingerprint_sysfs.ko"), ("oot", "fingerprint.ko"),
    ("dist", "cqhci.ko"), ("dist", "sdhci-msm.ko"),
    ("dist", "smp2p.ko"), ("dist", "qcom_pil_info.ko"), ("dist", "qcom_sysmon.ko"),
    ("dist", "qcom_q6v5.ko"), ("dist", "qcom_ramdump.ko"), ("dist", "qcom_q6v5_pas.ko"),
    ("dist", "qrtr-smd.ko"), ("dist", "qcom_glink_spss.ko"), ("dist", "glink_probe.ko"),
    ("oot", "subsys_compat.ko"), ("dist", "qcom_pd_mapper.ko"),
    ("oot", "frpc-adsprpc.ko"), ("oot", "a73xq_dsp_boot.ko"),
    ("dist", "rfkill.ko"), ("dist", "cfg80211.ko"),
    ("oot", "cnss_nl.ko"), ("oot", "cnss_prealloc.ko"), ("oot", "cnss_utils.ko"),
    ("oot", "wlan_firmware_service.ko"), ("oot", "icnss2.ko"),
    ("dist", "msm_geni_serial.ko"), ("oot", "btpower.ko"),
    ("dist", "snd-usb-audio-qmi.ko"),
    ("dist", "bam_dma.ko"), ("dist", "slimbus.ko"), ("dist", "slim-qcom-ngd-ctrl.ko"), ("oot", "bt_fm_slim.ko"),
    ("oot", "snd_event_dlkm.ko"), ("oot", "q6_pdr_dlkm.ko"), ("oot", "q6_notifier_dlkm.ko"),
    ("oot", "apr_dlkm.ko"), ("oot", "adsp_loader_dlkm.ko"), ("oot", "q6_dlkm.ko"),
    ("oot", "native_dlkm.ko"), ("oot", "pinctrl_lpi_dlkm.ko"), ("oot", "swr_dlkm.ko"),
    ("oot", "swr_ctrl_dlkm.ko"), ("oot", "platform_dlkm.ko"), ("oot", "stub_dlkm.ko"),
    ("oot", "hdmi_dlkm.ko"), ("oot", "wcd_core_dlkm.ko"), ("oot", "wcd9xxx_dlkm.ko"),
    ("oot", "mbhc_dlkm.ko"), ("oot", "bolero_cdc_dlkm.ko"), ("oot", "va_macro_dlkm.ko"),
    ("oot", "rx_macro_dlkm.ko"), ("oot", "tx_macro_dlkm.ko"), ("oot", "wsa_macro_dlkm.ko"),
    ("oot", "wcd938x_slave_dlkm.ko"), ("oot", "wcd938x_dlkm.ko"), ("oot", "wcd937x_slave_dlkm.ko"),
    ("oot", "wcd937x_dlkm.ko"), ("oot", "wsa883x_dlkm.ko"), ("oot", "pinctrl_wcd_dlkm.ko"),
    ("oot", "swr_dmic_dlkm.ko"), ("oot", "swr_haptics_dlkm.ko"), ("oot", "sec_audio_sysfs.ko"),
    ("oot", "snd-soc-wm-adsp.ko"), ("oot", "snd-soc-cirrus-amp.ko"), ("oot", "snd-soc-cs35l41-i2c.ko"),
    ("oot", "machine_dlkm.ko"),
    ("oot", "a73_modem_guard.ko"), ("dist", "msm_sharedmem.ko"), ("dist", "heap_mem_ext_v01.ko"),
    ("dist", "msm_memshare.ko"), ("dist", "glink_pkt.ko"), ("oot", "rmnet_mem.ko"),
    ("oot", "gsim.ko"), ("dist", "usb_f_gsi.ko"), ("oot", "ipam.ko"), ("oot", "ipanetm.ko"),
    ("oot", "rmnet_ctl.ko"), ("oot", "rmnet_core.ko"), ("oot", "rmnet_offload.ko"),
    ("oot", "rmnet_shs.ko"), ("oot", "dev_ril_bridge.ko"),
    ("oot", "wlan.ko"),
]

oot_aliases = []
for kind, fname in EXTRA_STAGES:
    if fname in BLOCK:
        sys.exit(f"ERROR: blocklisted module in EXTRA_STAGES: {fname}")
    if flavor == "aosp" and fname in ONEUI_ONLY:
        continue
    if kind == "dist":
        before = len(order)
        visit_dist(fname)
        for added in order[before:]:
            register_name(added, srcpath[added])
    else:
        p = find_oot_ko(fname)
        vm = modinfo_field(p, "vermagic")
        if not vm or not vm[0].startswith(krel + " "):
            sys.exit(f"ERROR: {fname} vermagic mismatch: got {vm!r}, expected prefix '{krel} '")
        raw_deps = []
        for dline in modinfo_field(p, "depends"):
            for d in dline.split(","):
                d = d.strip()
                if d:
                    raw_deps.append(d)
        resolved_deps = []
        dist_by_norm = {os.path.splitext(k)[0].replace("-", "_"): k for k in relpath}
        for d in raw_deps:
            norm = d.replace("-", "_")
            if norm not in name_to_file and norm in dist_by_norm and dist_by_norm[norm] not in BLOCK:
                cand = dist_by_norm[norm]
                before = len(order)
                visit_dist(cand)
                for added in order[before:]:
                    register_name(added, srcpath[added])
            if norm not in name_to_file:
                sys.exit(f"ERROR: {fname} depends on '{d}' which is not loaded before it")
            resolved_deps.append(name_to_file[norm])
        dep[fname] = resolved_deps
        seen.add(fname)
        order.append(fname)
        srcpath[fname] = p
        register_name(fname, p)
        mnames = modinfo_field(p, "name")
        mname = (mnames[0] if mnames else os.path.splitext(fname)[0]).replace("-", "_")
        for al in modinfo_field(p, "alias"):
            oot_aliases.append(f"alias {al} {mname}\n")

assert "tz_log_dlkm.ko" not in seen
assert order[-1] == "wlan.ko"

for m in order:
    shutil.copy2(srcpath[m], os.path.join(lm, m))

with open(os.path.join(lm, "modules.load"), "w") as f:
    for m in order:
        f.write(m + "\n")

with open(os.path.join(lm, "modules.dep"), "w") as f:
    for m in order:
        deps = [d for d in dep.get(m, []) if d in seen]
        f.write(f"{m}: {' '.join(deps)}\n" if deps else f"{m}:\n")

shipped_modnames = set(name_to_file.keys())
aliases = []
alias_src = os.path.join(modroot, "modules.alias")
if os.path.isfile(alias_src):
    with open(alias_src) as f:
        for line in f:
            parts = line.split()
            if len(parts) >= 3 and parts[0] == "alias" and parts[2].replace("-", "_") in shipped_modnames:
                aliases.append(line)
aliases.extend(oot_aliases)
with open(os.path.join(lm, "modules.alias"), "w") as f:
    f.writelines(aliases)

open(os.path.join(lm, "modules.softdep"), "w").close()
with open(os.path.join(lm, "modules.blocklist"), "w") as f:
    for b in sorted(BLOCK):
        f.write(f"blocklist {os.path.splitext(b)[0].replace('-', '_')}\n")

print(f"  staged {len(order)} modules for flavor={flavor} ({sum(os.path.getsize(os.path.join(lm, m)) for m in order)/1e6:.2f} MB)")
PY

echo "== Auditing all staged modules against strict Android 16 (6.12) GKI KMI (abi.stg) =="
python3 -I "$HERE/check-kmi-modules.py" "$TOP/gki/aarch64/abi.stg" "$LM" "$LM/modules.load"

: > "$LM/modules.options"
[ "$SHM_BRIDGE_OFF" = 1 ] && echo 'options qcom_scm a73_no_shm_bridge=1' >> "$LM/modules.options"
if [ "$ICE_RAW" = 1 ]; then
	echo 'options qcom_ice a73_no_hwkm=1' >> "$LM/modules.options"
	echo 'options ufshcd_crypto_qti a73_raw_keys=1' >> "$LM/modules.options"
fi
[ -n "${GPU_BUSY_UP:-}" ] && echo "options governor_msm_adreno_tz a73_busy_up_pct=$GPU_BUSY_UP" >> "$LM/modules.options"
echo 'options a73xq_dsp_boot rescan_after_adsp=1 hold_until_adsp=qcom,adsp-notify+qcom,msm-audio-apr+qcom,audio-ref-clk+qcom,msm-cdc-pinctrl+qcom,q6core-audio+qcom,adsp-loader' >> "$LM/modules.options"

if [ "$FLAVOR" = "aosp" ] && [ -f "$HERE/aosp-fstab.qcom" ]; then
	mkdir -p "$RD/first_stage_ramdisk"
	cp "$HERE/aosp-fstab.qcom" "$RD/first_stage_ramdisk/fstab.qcom"
	echo "== AOSP fstab.qcom (ext4/f2fs/erofs, no-AVB) injected into vendor_boot ramdisk"
fi

(cd "$RD" && find . -mindepth 1 | LC_ALL=C sort | cpio -o -H newc --quiet --owner=0:0) | lz4 -l -12 -q > "$K/vendor-ramdisk-a73.cpio.lz4"
printf '\0\0\0\0' >> "$K/vendor-ramdisk-a73.cpio.lz4"

VER_TAG="${NAME#aurora-}"

# ---------------------------------------------------------------- 6. Direct Images TWRP ZIP (OneUI & AOSP)
if [ "$FLAVOR" = "aosp" ] && [ -f "$HERE/a73-base-aosp/boot-base.img" ] && [ -f "$HERE/a73-base-aosp/vendor_boot-base.img" ]; then
	BASE_DIR="$HERE/a73-base-aosp"
else
	BASE_DIR="$HERE/a73-base"
fi
[ -f "$BASE_DIR/boot-base.img" ] || die "missing $BASE_DIR/boot-base.img"
[ -f "$BASE_DIR/vendor_boot-base.img" ] || die "missing $BASE_DIR/vendor_boot-base.img"

if [ "$FLAVOR" = "aosp" ]; then
	ZK="Aurora-Kernel-${VER_TAG}-aosp-a73xq-twrp.zip"
	TITLE_INSTALL="Aurora Kernel ${VER_TAG} AOSP ($UTS_REL)"
else
	ZK="Aurora-Kernel-${VER_TAG}-oneui-a73xq-twrp.zip"
	TITLE_INSTALL="Aurora Kernel ${VER_TAG} OneUI ($UTS_REL)"
fi

IMG_WORK=$ST/imgwork
ZIMG=$ST/zimg
mkdir -p "$IMG_WORK" "$ZIMG/images" "$ZIMG/META-INF/com/google/android"

cp "$BASE_DIR/boot-base.img" "$IMG_WORK/boot-in.img"
truncate -s 100663296 "$IMG_WORK/boot-in.img"
cp "$BASE_DIR/vendor_boot-base.img" "$IMG_WORK/vendor_boot-in.img"
truncate -s 100663296 "$IMG_WORK/vendor_boot-in.img"

"$AKH" mkboot "$IMG_WORK/boot-in.img" "$K/Image" "$IMG_WORK/boot-full.img"
"$AKH" mkvendor "$IMG_WORK/vendor_boot-in.img" "$K/vendor_boot.dtb" "$K/vendor-cmdline.txt" \
	"$K/vendor-ramdisk-a73.cpio.lz4" "$IMG_WORK/vendor_boot-full.img"
"$AKH" budget "$IMG_WORK/boot-full.img" "$IMG_WORK/vendor_boot-full.img"

trim4k() {
	local src=$1 dst=$2
	local csz=$("$AKH" info "$src" | sed -n 's/^content_size=//p')
	local aligned=$(( (csz + 4095) / 4096 * 4096 ))
	dd if="$src" of="$dst" bs=4096 count=$(( aligned / 4096 )) status=none
}
trim4k "$IMG_WORK/boot-full.img" "$ZIMG/images/boot.img"
if [ -n "${KSU_KSUD:-}" ] && [ -x "${KSU_KSUD}" ]; then
	echo "== patching boot.img with official KernelSU LKM (android16-6.12)"
	KSU_STAGE="$ST/ksu-boot"
	mkdir -p "$KSU_STAGE"
	KSU_ARGS=(boot-patch --boot "$ZIMG/images/boot.img" --kmi android16-6.12 --arch aarch64 --out "$KSU_STAGE" --out-name boot.img)
	[ -n "${KSU_KO:-}" ] && [ -f "${KSU_KO}" ] && KSU_ARGS+=(--module "$KSU_KO")
	"$KSU_KSUD" "${KSU_ARGS[@]}"
	[ -s "$KSU_STAGE/boot.img" ] || die "ksud boot-patch did not produce boot.img"
	mv "$KSU_STAGE/boot.img" "$ZIMG/images/boot.img"
	BOOT_SZ=$(stat -c %s "$ZIMG/images/boot.img")
	[ "$BOOT_SZ" -le 100663296 ] || die "KSU-patched boot.img exceeds 96 MiB ($BOOT_SZ bytes)"
	truncate -s $(( (BOOT_SZ + 4095) / 4096 * 4096 )) "$ZIMG/images/boot.img"
	TITLE_INSTALL="${TITLE_INSTALL} + KernelSU LKM"
	echo "== boot.img patched with official KernelSU LKM ($(stat -c %s "$ZIMG/images/boot.img") bytes)"
fi
trim4k "$IMG_WORK/vendor_boot-full.img" "$ZIMG/images/vendor_boot.img"
DTBO_SZ=$(stat -c %s "$K/dtbo.raw")
cp "$K/dtbo.raw" "$ZIMG/images/dtbo.img"
truncate -s $(( (DTBO_SZ + 4095) / 4096 * 4096 )) "$ZIMG/images/dtbo.img"

printf '# Dummy file\n' > "$ZIMG/META-INF/com/google/android/updater-script"
cat > "$ZIMG/META-INF/com/google/android/update-binary" <<UBEOF
#!/sbin/sh
OUTFD=/proc/self/fd/\$2
ZIPFILE="\$3"
TMPDIR="/tmp/aurora-flash"
ui_print() { while [ "\$1" ]; do echo -e "ui_print \$1\nui_print" >> "\$OUTFD"; shift; done; }
set_progress() { echo "set_progress \$1" >> "\$OUTFD"; }
ui_print "********************************************"
ui_print "    $TITLE_INSTALL"
ui_print "          Galaxy A73 5G (a73xq)             "
ui_print "             by @eversonsouzz               "
ui_print "********************************************"
if ! getprop ro.boot.bootloader | grep -qE "A736"; then ui_print "! Not Galaxy A73 5G, aborting"; exit 1; fi
rm -rf "\$TMPDIR" && mkdir -p "\$TMPDIR"
unzip -o "\$ZIPFILE" "images/boot.img" "images/vendor_boot.img" "images/dtbo.img" -d "\$TMPDIR" >/dev/null || exit 1
wipe_tail() {
  dev="\$1"
  real=\$(readlink -f "\$dev" 2>/dev/null || echo "\$dev")
  blk=\$(basename "\$real")
  sz_4k=""
  if [ -r "/sys/class/block/\$blk/size" ]; then
    sz_512=\$(cat "/sys/class/block/\$blk/size" 2>/dev/null)
    [ -n "\$sz_512" ] && sz_4k=\$(( sz_512 / 8 ))
  elif command -v blockdev >/dev/null 2>&1; then
    sz_b=\$(blockdev --getsize64 "\$dev" 2>/dev/null || echo 0)
    sz_4k=\$(( sz_b / 4096 ))
  fi
  if [ -n "\$sz_4k" ] && [ "\$sz_4k" -gt 16 ]; then
    dd if=/dev/zero of="\$dev" bs=4096 seek=\$(( sz_4k - 16 )) count=16 conv=notrunc 2>/dev/null || true
  fi
}
set_progress 20; ui_print "- Flashing boot.img..."
wipe_tail "/dev/block/bootdevice/by-name/boot"
dd if="\$TMPDIR/images/boot.img" of="/dev/block/bootdevice/by-name/boot" bs=4M || exit 1
set_progress 50; ui_print "- Flashing dtbo.img..."
wipe_tail "/dev/block/bootdevice/by-name/dtbo"
dd if="\$TMPDIR/images/dtbo.img" of="/dev/block/bootdevice/by-name/dtbo" bs=4M || exit 1
set_progress 80; ui_print "- Flashing vendor_boot.img..."
wipe_tail "/dev/block/bootdevice/by-name/vendor_boot"
dd if="\$TMPDIR/images/vendor_boot.img" of="/dev/block/bootdevice/by-name/vendor_boot" bs=4M || exit 1
sync; set_progress 100; rm -rf "\$TMPDIR"
ui_print "$TITLE_INSTALL installed successfully!"
UBEOF
chmod 0755 "$ZIMG/META-INF/com/google/android/update-binary"
python3 -I "$HERE/detzip.py" "$OUT/$ZK" "$ZIMG"

(cd "$OUT" && sha256sum "$ZK" > SHA256SUMS)
unzip -tq "$OUT/$ZK" > /dev/null || die "$ZK: unzip -t failed"
ls -lh "$OUT"
cat "$OUT/SHA256SUMS"
