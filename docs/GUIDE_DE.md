# Ultimativer Leitfaden: Linux 6.12 auf dem Galaxy A73 5G (`a73xq` — Aurora Kernel) in Betrieb nehmen, verstehen & bauen

Dieses Dokument enthält **jedes technische Detail** darüber, wie **Aurora Kernel v2.1 (Linux 6.12.97)** in Betrieb genommen, für strikte GKI-KMI-Kompatibilität gehärtet und für das **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** gebaut wurde — sowohl für **One UI (One UI 8 & 9)** als auch für **AOSP / LineageOS** (verifiziert auf **Axion Android 16** und **LineageOS 24 / Android 17**).

Es ist so geschrieben, dass **jeder** alles **Schritt für Schritt und eigenständig** lernen, reproduzieren, anpassen und debuggen kann.

---

## 1. Wie läuft Linux 6.12 auf einem Smartphone von 2022 (Linux 5.4)?

Das Galaxy A73 5G nutzt den **Qualcomm Snapdragon 778G (`SM7325` / Codename `yupik`)**, der ursprünglich mit **Linux 5.4** ausgeliefert wurde. Ein Smartphone von Grund auf direkt von 5.4 auf 6.12 zu bringen, ist normalerweise nahezu unmöglich — was es beim SM7325 ermöglicht, ist sein IoT-Schwesterchip:

- Qualcomm fertigt den Industrie-/IoT-Chip **QCM6490 (`yupik-iot` / `katmai`)**, der im Wesentlichen **dasselbe Silizium** wie der Snapdragon 778G (`SM7325`) teilt.
- Da der QCM6490 über langfristigen IoT-Support verfügt, hat Qualcomm (**CodeLinaro / CLO**) seine SoC-Treiber offiziell bis **Linux 6.12** weitergepflegt.
- Aurora Kernel kombiniert **3 Säulen**:
  1. **GKI-Kern:** Google Android Common Kernel (**ACK `android16-6.12-2026-12_r7`**, Linux `6.12.97`, KMI 7), ausgerichtet auf die strikte `android16-6.12`-KMI (`gki/aarch64/abi.stg`).
  2. **SoC-Treiber (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + Qualcomm-`techpack/`-Bäume (Adreno 642L GPU, MSM DRM Display, Spectra Kamera, Bolero/Q6 Audio, Venus Video, WCN6750 WLAN/BT, DataIPA/RMNET Modem, SecureMSM).
  3. **Galaxy A73 5G Board-Treiber (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (Laderegler/Fuelgauge/MUIC/USB-PD/LEDs), Synaptics S3908 Touchscreen (mit VBUS-Ladegerät-Störungsunterdrückung), alle 4 A73-AMOLED-Panels, optischer Fingerabdrucksensor Goodix GW9558X, Cirrus Logic CS35L41 Stereoverstärker, NXP PN547 NFC, Vibrator, ADSP-Sensoren und `exfat_aurora.ko`.

> [!NOTE]
> **Warum enthält das Repository nicht 1,3 Millionen Linux-Commits?**
> Die vollständige Git-Historie von Linux + ACK 6.12 überschreitet **4 GB**, stößt an GitHub-Push-/Pack-Limits und verlangsamt das Klonen auf Termux und in der CI. Aurora startet mit **4 sauberen, geschichteten Basis-Commits** (`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → A73-Treiber/DTS + `build.sh` + CI), und jede Änderung darüber hinaus hat eine normale Commit-Historie.

---

## 2. Vollständige Roadmap: Linux 6.12 von Grund auf in Betrieb nehmen (7 Phasen)

Wenn du lernen möchtest, wie man **Linux 6.12 ab Tag eins auf einem 5.4-Qualcomm/Samsung-Gerät in Betrieb nimmt**, folge diesen 7 realen Engineering-Phasen:

### Phase 1 — Eine Linux-6.12-SoC-Basis finden
- Prüfe, ob dein SoC (oder ein IoT-Schwesterchip) offiziellen 6.12-Support bei Qualcomm CLO hat (für SM7325: **QCM6490 / `yupik-iot`**).
- Beschaffe **Google ACK `android16-6.12`**, den **CLO-`qcom-soc`-6.12-Baum** sowie dessen Vendor-Konfigurationsfragment (`lahaina_perf.fragment`).

### Phase 2 — Minimale Core-ACK-Patches anwenden (GKI sauber halten!)
Im Aurora Kernel bleibt der ACK-Kern nahezu vollständig unangetastet, damit die strikte `android16-6.12`-GKI-Kompatibilität erhalten bleibt (deshalb funktionieren auch **KernelSU LKM** und Drittanbieter-`AnyKernel3`-GKI-Images ohne jegliche In-Tree-Patches direkt out of the box!). Nur 2 Kernänderungen stecken in Auroras eigenem `Image`:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): setzt `COMMAND_LINE_SIZE` auf **`4096`** — Samsungs ABL-Bootloader hängt ca. 3,2 KiB an Boot-Argumenten an; der Linux-Standardwert `2048` schneidet sie ab. *(Für Drittanbieter-2048-Byte-GKI-Images spiegelt `a52sxq_dsp_boot.ko` zusätzlich ungekürzte `/chosen/bootargs` nach `/firmware/android` — siehe Abschnitt 13.)*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): exFAT-Verzeichnis-Readahead + `blk_start_plug`-Optimierung für schnelles Auflisten von SD-Karten-Ordnern auf Android-/Samsung-Speichern. *(Für ungepatchte Drittanbieter-GKI-Images liefert Aurora zusätzlich das Out-of-Tree-KMI-saubere **`exfat_aurora.ko`** mit — siehe Abschnitt 13.)*

### Phase 3 — Sauberes GKI bauen (`out/gki`) + `qcom-soc` bereitstellen (`out/lahaina`)
- Richte die exakte `android16-6.12`-Toolchain ein (**`AOSP Clang r536225`**, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Baue `Image` + `Module.symvers` in `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`) mit **`KBUILD_GENDWARFKSYMS_STABLE=1`** und **`-D__ANDROID_COMMON_KERNEL__`**, und deaktiviere `CONFIG_RUST_INLINE_HELPERS` (verhindert Fehlkompilierung durch LLVM 19.1.1 rustc-Bitcode vs. LLVM 19.0.1 clang in `__ashmem_init`).
- Führe das **`qcom-soc`-Staging** aus (`ensure_soc_staging()` in `build.sh`): kopiert `drivers/`, `net/` und Dateien aus `techpack/qcom-soc/common_sources.bzl` nach `out/soc-repo-staging`, legt `techpack/qcom-soc/` darüber und wendet **3 Kompatibilitäts-Diffs** an:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Konfiguriere `out/lahaina` mit `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, baue die SM7325-SoC-Module und baue `yupik.dtb` mit Symbolen (`DTC_FLAGS=-@`).

### Phase 4 — Device Tree (DTB + DTBO) & 5.4 → 6.12 Firmware-Brücken zusammenstellen
- Extrahiere die Stock-DTB/DTBO vom Gerät und organisiere Board-Nodes nach Subsystem unter `arch/arm64/boot/dts/samsung/a73xq/`.
- Validiere Overlays immer mit `fdtoverlay` und `ufdt-host/check.sh` (simuliert die Samsung-ABL-Prüfung **vor** dem Flashen).
- Wende die 5.4-Firmware-Brücken-Fixups an (detailliert in Abschnitt 5 & Abschnitt 9).

### Phase 5 — Erster Boot (First-Stage-Mount + Konsole)
- **Goldene Regel beim Bring-up:** Versuche niemals, Kamera, Audio und WLAN schon am ersten Tag zum Laufen zu bringen!
- Packe nur das absolute Minimum an Modulen in die `vendor_boot`-First-Stage-Ramdisk, das benötigt wird, um UFS (`/system`, `/vendor`, `/data`) einzuhängen und ADB zu erreichen: Clocks (`clk_qcom`, `gcc_sc7280`), Regulatoren, RPMh, Pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` sowie PON/Watchdog.
- Falls vor ADB eine Kernel-Panic auftritt, ziehe `/sys/fs/pstore` oder `sec_log` über TWRP.

### Phase 6 — Board-Treiber (`techpack/`) Subsystem für Subsystem portieren
Sobald das Gerät bootet und du `dmesg` + `logcat` hast, nimm die Subsysteme in dieser Reihenfolge in Betrieb:
1. **Display + Touch** (Bildausgabe + Eingabe + VBUS-Ladegerät-Störungsunterdrückung).
2. **Power / Akku / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Video (`msm-vidc` mit `.mdt`) + Audio (Bolero + Cirrus CS35L41)**.
4. **WLAN / BT (`qcacld-3.0`, `icnss2`) + Modem (`dataipa`, `datarmnet`, `dev_ril_bridge`, QRTR-SSR-ioctl)**.
5. **Kamera (Spectra 6.12) + optischer Fingerabdruck (Goodix GW9558X) + NFC (PN547) + Sensoren (ADSP)**.

> [!TIP]
> **Die häufigsten Linux-5.4 → 6.12-Treiber-API-Änderungen beim Portieren:**
> - `platform_driver.remove` und `i2c_driver.remove` geben nun `void` zurück (nicht mehr `int`).
> - `i2c_driver.probe` akzeptiert nur noch `(struct i2c_client *)` (kein `const struct i2c_device_id *`).
> - `class_create("name")` erwartet kein `THIS_MODULE` mehr.
> - `strlcpy()` wurde entfernt → durch `strscpy()` ersetzen.
> - Veraltetes `of_get_named_gpio` → auf `gpiod` oder aktualisierte Helfer migrieren.
> - Tripless-Thermal-Zonen → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.
> - Strikte GKI-KMI-Module müssen `__symbol_get()`/`__symbol_put()` vermeiden und wo nötig `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` importieren (siehe Abschnitt 13).

### Phase 7 — ROM-Anpassungen, striktes KMI-Audit, einzelnes Build-Skript & CI
- Halte Unterschiede zwischen One UI und AOSP minimal und gezielt (nur 11 Dateien über beide Branches!).
- Prüfe jede paketierte `.ko`-Datei automatisch gegen `gki/aarch64/abi.stg` mittels `scripts/aurora/check-kmi-modules.py`.
- Fasse alle Stufen in einem reproduzierbaren `build.sh` zusammen und binde GitHub Actions (`.github/workflows/build.yml`) mit stufenweisem Caching und automatischer Veröffentlichung auf **GitHub Releases**, **GitHub Actions Artifacts** und **Gofile** an.

---

## 3. GKI-2.0-Architektur & vollständige 14-Stufen-Übersicht von `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 Out-of-Tree techpack/-Modulstufen (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB-Fixups + DTBO ufdt + check-kmi-modules.py + Ramdisk + TWRP ZIP)"]
```

### Konfigurationsdateien (warum es keine einzelne monolithische `a73xq_defconfig` gibt)
| Datei | Zweck |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Upstream-Google-GKI-Basis (bleibt unangetastet). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora-GKI-Überschreibungen (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, LZ4-Standard-ZRAM, `CONFIG_THERMAL_STATISTICS=y`, `# CONFIG_RUST_INLINE_HELPERS is not set` zur Vermeidung der LLVM-19.1.1/19.0.1-`__ashmem_init`-Panic). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Aktiviert SM7325-SoC-Module (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m` usw.) ausschließlich in `out/lahaina`. |

### Jede [`build.sh`](../build.sh)-Stufe in Abhängigkeitsreihenfolge
1. **`gki`** — Baut das Linux-6.12-GKI-`Image` + GKI-Module (`out/gki`) mit `clang-r536225`, `KBUILD_GENDWARFKSYMS_STABLE=1` und `-D__ANDROID_COMMON_KERNEL__`, passend zu den offiziellen `android16-6.12`-KMI-CRCs (`scripts/aurora/check-kmi.py`).
2. **`config`** — Führt `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` mit `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` zusammen, führt `modules_prepare` aus und verlinkt `Module.symvers`/`vmlinux` aus `out/gki` nach `out/lahaina`.
3. **`soc`** — Richtet `out/soc-repo-staging` ein (mit den 3 Patches) und baut die SM7325-`qcom-soc`-Module (einschließlich `af_qrtr.c` mit Samsungs `IPC_SUB_IOCTL_SUBSYS_GET_RESTART`-Modem-SSR-ioctl).
4. **`dtbs`** — Baut die Basis-`yupik.dtb` (`DTC_FLAGS=-@`).
5. **`collect`** *(und `hydrate` für gecachte CI)* — Sammelt `Image`, `yupik.dtb`, gestrippte Module und `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 A73-AMOLED-Panels, exportiert `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L, KMI-sauberer `kernfs_find_and_get`-Devfreq-Zugriff).
8. **`touch`** — `sec_core` (mit `SEC_INPUT_VBUS=1` und `sec_input_vbus_bind_ops()`) + Synaptics S3908 (Ladegerät-Störungsunterdrückung) + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko` (mit 5-GHz-Regulierungs-Fallback für nicht unterstützte Ländercodes wie `SY` → `AE` sowie freigeschalteter 5-GHz-WLAN- + Mobile-Hotspot-Gleichzeitigkeit).
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (wendet [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) und [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) nativ im Kernelspace ohne SELinux-Denials an und spiegelt `/chosen/bootargs` `androidboot.*` während `first_stage_init` nach `/firmware/android`).
11. **`power`** — Vollständiger A73-Power-Stack (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, Charger, Pmeter, Fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (extcon-Brücke zu `dwc3-msm`), `usb_notify_layer` (überträgt VBUS-Notifier-Ops an `sec_common_fn`), `sec_thermistor` (Samsung-sysfs + `ap-therm`/`pa-therm`/`wf-therm`-Thermal-Zonen), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (Split-`.mdt`-Firmware-Loader).
14. **`fingerprint`** — Optischer Goodix-GW9558X-UDFPS-Sensor.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (überträgt DRB-Notifier an `msm_drm`).
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko` (KMI-sauberer VFS-Wrapper + direkte `sec_vibrator`-Anbindung).
18. **`oneui`** — One-UI-Kompatibilitätsmodule + **`exfat_aurora.ko`** (Out-of-Tree-KMI-sauberer exFAT-Treiber mit Verzeichnis-Readahead + `blk_start_plug`) + natives Linux-6.12-`ntfs3.ko`.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Führt `scripts/aurora/package-zip.sh` aus (inklusive striktem KMI-Audit über `scripts/aurora/check-kmi-modules.py`).

---

## 4. Vollständiges A73-Device-Tree-Inventar (`arch/arm64/boot/dts/samsung/a73xq/`)

| Datei | Was konfiguriert wird |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Haupt-Board-Overlay, das in `yupik.dtb` (`vendor_boot`) integriert wird. |
| `a73xq-realboot-dtbo.dts` | Finales Board-DTBO, das in `dtbo.img` verpackt wird (Zuordnung durch ABL `qcom,board-id`). |
| `a73xq-power.dtsi` | S2MU106- + SM5451-PMICs, Akkutabellen, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` und ADC-Pins (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 Firmware-Varianten nach `lcd_id`, `support_fod`, `support_vrr`, `support_vbus_notifier` (`support_dex_mode` nur auf `oneui`). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | Alle 4 A73-AMOLED-Panels, DSI-Clocks sowie SDE-/HBM-Einstellungen. |
| `a73xq-audio.dtsi` | Cirrus Logic CS35L41 Stereoverstärker (`18-0040`, `18-0041`) + Bolero/WCD938x-Routing. |
| `a73xq-camera.dtsi` | Alle 6 Kamerasensoren (108MP + OIS + S2MPB03 PMIC). |
| `a73xq-fingerprint.dtsi` | Optischer Unter-Display-Sensor Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) und Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC, DC-Haptikmotor, Argos-Netzwerk-Tuning. |

---

## 5. 6-Schritte-Packaging-Pipeline ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel-`Image`:** verifiziert `COMMAND_LINE_SIZE=4096` in `System.map`.
2. **Zusammengeführte A73-DTB (`vendor_boot.dtb`):**
   - Führt `a73xq-bringup-overlay.dtbo` in `yupik.dtb` zusammen.
   - Führt [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) aus (entfernt SCMI `protocol@80`/`81`, damit `qcom-pmu-lib`/`memlat` im AP-Modus laufen; korrigiert den L3-EPSS-Offset `0x0920` → `0x90`).
   - Führt [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) aus (setzt `THERMAL_NO_LIMIT = 0xffffffff`).
   - Führt `ipa-iova-fix.sh` aus (IPA-IOVA-Fixup).
   - Injiziert `/chosen/bootargs` mit **`android_arch_task_struct_size=512`** (zwingend erforderlich, damit WALT `task_struct` nicht beschädigt und keinen Bootloop auslöst), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **Gepaddetes DTBO (`dtbo.img`) + ABL-Validierung (`ufdt-host/check.sh`):**
   - Paddet das DTBO und führt denselben `libufdt`-Overlay-Prüfer aus, den Samsung/Qualcomm ABL nutzt, um fehlerhafte Overlays schon vor dem Flashen abzufangen.
4. **Vendor-Cmdline (`vendor-cmdline.txt`) & bereinigte Basis-Ramdisk:**
   - Aus der Basis-`vendor_boot-base.img` wurden **94 veraltete Legacy-5.4.302-Module entfernt** (Schrumpfung von 8,00 MB auf 1004 KB bei Erhalt von `header_version=3`, `first_stage_ramdisk/fstab.qcom` und allen 4 Synaptics-S3908-Touch-Firmwares).
   - Setzt `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `androidboot.a52sxq.k612vb=1` (erforderlich von One UI `netbpfload.rc`, damit Tethering APEX `netbpfload` statt 5.4 `netbpfload_a52b` läuft und `netd1shot-fail` verhindert wird), `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
   - Auf **`aosp`** wird zusätzlich **`androidboot.verifiedbootstate=orange`** übergeben, sodass `init` das entsperrte Gerät erkennt (überschreibt Samsungs leeres ABL-`androidboot.verifiedbootstate=`) und `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`) lädt — dies behebt `netd1shot-fail` unter LineageOS 24 / Android 17.
5. **First-Stage-Modul-Ramdisk (`first-stage.py` + `a52boot`) + striktes KMI-Audit (`check-kmi-modules.py`):**
   - Löst die exakte `depmod`/`modules.load`-Reihenfolge für First-Stage- und Second-Stage-Module auf (lädt `exfat_aurora.ko` vor `sdfat.ko` sowie `sec_vibrator.ko` + `dc_vibrator.ko` vor `adsp_factory_dlkm.ko`).
   - Führt [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) über **jede paketierte `.ko`-Datei** gegen [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) aus (Symbole + CRCs in exakter `modules.load`-Reihenfolge) — bricht den Build sofort ab, falls sich irgendein Nicht-KMI-Symbol einschleicht.
   - Auf dem **`aosp`**-Branch wird [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) in die `vendor_boot`-Ramdisk gepackt (`ext4`/`f2fs`/`erofs`, ohne AVB).
6. **Direktes TWRP-ZIP (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Verwendet das Rust-Tool `a52boot` + `detzip.py`, um ein deterministisches flashbares TWRP-ZIP in `out-aurora/` + `SHA256SUMS` zu erzeugen.

---

## 6. Exakte Unterschiede zwischen `oneui` und `aosp` (nur 11 Dateien!)

| Datei | Was sich auf dem `aosp`-Branch ändert (verifiziert auf **Axion Android 16** & **LineageOS 24**) |
| --- | --- |
| [`build.sh`](../build.sh) | Ändert den Standard-`FLAVOR` von `oneui` auf `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Stellt das `fod_pressed`-sysfs + `sysfs_notify()` bereit, das vom LineageOS-/AOSP-UDFPS-Sensor erwartet wird. |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | Sendet `KEY_BLACK_UI_GESTURE` (`0x1c7`) **nur** für `SPONGE_EVENT_TYPE_SINGLE_TAP`, wodurch unbeabsichtigte haptische Vibrationen beim Antippen des Fingerabdruckbereichs im entsperrten Zustand unter AOSP/Axion eliminiert werden. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Setzt `vdd->finger_mask` und `finger_mask_bl_level` in `ss_panel_off_post()` zurück, damit HBM beim Ausschalten des Bildschirms niemals hängen bleibt. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Entfernt `support_dex_mode;`, sodass `sec_touchpad` (`INPUT_PROP_POINTER`) unter AOSP nicht registriert wird und der Mauszeiger auf dem Sperrbildschirm nach dem Boot verschwindet (bleibt auf `oneui` für DeX erhalten). |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | Aktiviert einen 80-ms-WALT-`input_boost` (`1152000` Silver / `1228800` Gold) und neutrales `policy4`/`policy7` `walt/boost = 0` unter AOSP (One UI nutzt stattdessen Samsungs Touch Booster). |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | Packt [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) und setzt `androidboot.verifiedbootstate=orange`, damit `/debug_ramdisk/adb_debug.prop` geladen wird (`ro.bpf.kver_override=6.12.97`) und `netd1shot-fail` unter LineageOS 24 behoben wird. |

### Gemeinsame Verbesserungen in beiden Branches (`oneui` & `aosp`)
- **Vereinheitlichte strikte `android16-6.12`-GKI-KMI:** Alle Vendor-Module bestehen `check-kmi-modules.py` gegen `gki/aarch64/abi.stg`, was die nahtlose Nutzung von Drittanbieter-`AnyKernel3`-GKI-Images (Google GKI, WildKernels, KernelSU-Next, SUSFS) ermöglicht — vollständige Details siehe Abschnitt 13.
- **`exfat_aurora.ko`:** Out-of-Tree-KMI-sauberer exFAT-Treiber mit Verzeichnis-Readahead + `blk_start_plug`, der das eingebaute ungepatchte GKI-`exfat` während `first_stage_init` ersetzt, sodass das Auflisten von SD-Karten-Ordnern auf One UI und AOSP selbst mit Drittanbieter-GKI-Images schnell bleibt.
- **`/chosen/bootargs` → `/firmware/android`-Spiegelung (`a52sxq_dsp_boot.ko`):** Stellt `ro.boot.em.model`, `ro.boot.rp`, `ro.boot.bootloader` sowie die WPSS-WLAN-Firmware-Auswahl wieder her, wenn Drittanbieter-GKI-Images `/proc/cmdline` bei `COMMAND_LINE_SIZE=2048` abschneiden.
- **Modem-SSR-QRTR-ioctl ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)):** Implementiert Samsungs `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) mithilfe des KMI-exportierten `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` auf `qcom,yupik-modem-pas` und behebt `RADIO_UNAVAILABLE` (fehlende IMEI/Baseband) beim ersten One-UI-Boot nach Format Data / CSC-Preconfig.
- **5-GHz-WLAN-Ländercode-Fallback (`qcacld-3.0`):** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) und [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) leiten nicht unterstützte Ländercodes (wie `SY`) auf `AE` um, sodass 5-GHz-WLAN aktiviert bleibt.
- **5-GHz-WLAN + Mobiler Hotspot gleichzeitig (`qcacld-3.0`):** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) ignoriert Samsungs Vendor-INI-Flag `skip_6g_and_indoor_freq_scan=1` (`skip_6g_and_indoor_freq = false`) und [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) behält die gleichzeitige passive Verweilzeit (110 ms) auf Non-DBS-WCN6750 bei, sodass 5-GHz-Indoor-/DFS-Netzwerke auch bei aktivem Mobile Hotspot (SoftAP) sichtbar, verbindbar und mit voller Geschwindigkeit nutzbar bleiben.
- **Synaptics S3908 VBUS-Ladegerät-Störungsunterdrückung:** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` verdrahtet `DC_ENABLE_CHARGER_CONNECTED` über `sec_input_vbus_bind_ops()` und behebt Geisterberührungen (Ghost-Touches) beim Laden (`nlvl=255`).
- **`CONFIG_THERMAL_STATISTICS=y`** in `vendor/a73xq_gki.fragment` (Statistiken für Thermal HAL / `dumpsys thermalservice`).
- **Standard-Thermal-Zonen (`ap-therm`, `pa-therm`, `wf-therm`)** direkt in [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) registriert (kein DTS-Pinctrl-Konflikt, One-UI-sysfs bleibt unangetastet).
- **VoIP `VOIP_MAX_Q_LEN`** in [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, dynamische Allokation pro Anruf).
- **USB/MTP/ADB (`a52sxq_usb_glue`):** `dwc3-msm` erzeugt `/sys/class/udc/a600000.dwc3` dynamisch beim Einstecken des Kabels (`EXTCON_USB=true`); ein leeres `/sys/class/udc` im nicht angesteckten Zustand ist erwartetes Verhalten.
- **KernelSU (LKM):** Funktioniert direkt out of the box, da `Image` ein unmodifiziertes GKI 6.12.97 ist.

---

## 7. Von Grund auf selbst bauen (lokal oder via GitHub Actions)

### Host-Voraussetzungen (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Benötigte Toolchains:
- **AOSP Clang `clang-r536225`** *(offizielle `android16-6.12`-Toolchain passend zu `build.config.constants`)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`** mit Target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Einfachster Weg: Forke das Repository und starte [`.github/workflows/build.yml`](../.github/workflows/build.yml) in GitHub Actions — der Workflow lädt alle Toolchains automatisch herunter, cached jede Stufe, führt das strikte KMI-Audit durch und veröffentlicht das flashbare TWRP-ZIP auf **GitHub Releases**, **GitHub Actions Artifacts** und **Gofile**.)*

### Lokale Build-Befehle
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Vollständiger Build + TWRP-ZIP (AOSP oder One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Schneller inkrementeller Rebuild einer einzelnen Stufe + ZIP neu packen (z. B. power, touch, audio):
./build.sh power zip
```

---

## 8. Checkliste für das Debugging direkt auf dem Gerät (Termux + Root)

| Symptom | Termux-Befehl (`su`) | Worauf zu achten ist |
| --- | --- | --- |
| **Treiberfehler / Boot-Problem** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Suche nach `probe failed`, `-ENOENT` (fehlende Firmware), `Unknown symbol` oder `Call trace`. |
| **Mauszeiger / seltsamer Touch** | `su -c 'getevent -lp'` | Suche nach Geräten mit `INPUT_PROP_POINTER` (z. B. `sec_touchpad`) oder `REL_X`/`BTN_MOUSE`. |
| **Akku / Thermik** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Prüfe Temperaturen (`AP`, `PA`, `BAT`), `capacity` und `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Bei angeschlossenem USB-Kabel müssen `a600000.dwc3` und `mtp,adb` erscheinen. |
| **Drittanbieter-GKI-Bootargs / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | Prüfe, ob `exfat_aurora` geladen ist und `/firmware/android` `em.model`, `rp` und `bootloader` spiegelt. |
| **WALT-Touch-Boost-Tuning** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Testet Touch-Boost live ohne Neukompilierung. |
| **Kamera / Sensoren / Audio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Bestätige 6 Kameras (`0..4, 54`), 33 Sensoren + UDFPS und `lahaina-yupikidp-snd-card`. |

Mit dieser vollständigen Übersicht (**QCM6490/ACK-Basis → minimale Core-Patches → 14-stufiges `build.sh` → DTS + 5.4→6.12-Brücken → One UI vs. AOSP → Debugging am Gerät**) tauchen wir nun tiefer in die **Low-Level-Engineering-Mechanismen** ein, damit du wirklich jede Ebene des Linux-6.12-Bring-ups beherrschst.

---

## 9. Boot-Anatomie des Galaxy A73 5G (ABL → Linux 6.12 → Android)

Zu verstehen, **was in den ersten Sekunden nach dem Drücken der Einschalttaste passiert**, trennt bloßes Raten von echtem Kernel-Engineering:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Liest boot.img (Image + PROCA-Magic bei 0x28)"]
    A --> C["Liest vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Liest dtbo.img (a73xq-realboot-dtbo.dtbo per board-id zugeordnet)"]
    B --> E["2. ABL wendet DTBO auf DTB an (libufdt) und verkettet Cmdlines"]
    C --> E
    D --> E
    E --> F["3. Springt in das Linux-6.12-Image (sauberes GKI oder Drittanbieter-AnyKernel3)"]
    F --> G["4. First-Stage Init (lädt Ramdisk-Module, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot spiegelt /chosen/bootargs -> /firmware/android; mountet /data (ICE-Raw-Keys)"]
    H --> I["6. Second-Stage Init (lädt techpack/*.ko + liest ro.boot.* aus dem DT)"]
    I --> J["7. Android-HALs, SurfaceFlinger, Zygote -> Startbildschirm"]
```

### Die 5 „Geheimnisse“, ohne die ein 5.4-Samsung-Gerät kein Linux 6.12 bootet
Diese sind in [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) und in `modules.options` innerhalb der Ramdisk konfiguriert:

| Einstellung | Ort | Warum sie zwingend erforderlich ist |
| --- | --- | --- |
| **PROCA-Magic (`0xecefecef` bei Offset `0x28`)** | Roher `Image`-Header (`PROCA_MAGIC=1`) | Samsungs ABL prüft diese 4 Bytes im ARM64-Kernel-Header; ohne sie kann der Boot abgelehnt werden oder fehlschlagen. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | Die TrustZone-(TZ-)Firmware aus der 5.4-Ära implementiert die 6.12-SHM-Bridge nicht; bleibt sie aktiv, führt das zu TZ-SCM-Fehlern/Panics. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **Kritisch für `/data`!** Die 5.4-Firmware erwartet rohe ICE-(Inline Crypto Engine-)Schlüssel statt 6.12-HWKM. Ohne diese Option schlägt das Entschlüsseln/Mounten von `/data` fehl. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Hält das Probing von Audio-/ADSP-Treibern (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) zurück, bis der ADSP vollständig gebootet hat, und verhindert Boot-Race-Conditions. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Justiert die Schwelle für das Hochtakten der Adreno-642L-GPU. |

### Wie `first-stage.py` die Modulreihenfolge der Ramdisk erstellt
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) ermittelt automatisch, welche `.ko`-Module in der `vendor_boot`-Ramdisk liegen müssen:
1. Startet mit Qualcomms offizieller Lahaina-Liste (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. Entfernt reine Snapdragon-888-Module (`SM8350_ONLY`: `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko` usw.).
3. Fügt USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`), PMIC-Tasten/GPIOs (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`) und `exfat_aurora.ko` (vor `sdfat.ko` eingereiht) hinzu.
4. Durchläuft `modules.dep` rekursiv, sodass `modules.load` **Abhängigkeiten immer vor ihren Konsumenten lädt**.

---

## 10. Praktische C-Beispiele: Einen 5.4-Treiber von Hand auf Linux 6.12 portieren

Reale **Vorher-(Linux 5.4)**- vs. **Nachher-(Linux 6.12)**-Muster, denen du beim Portieren von Samsung-/Qualcomm-Treibern ständig begegnen wirst:

### 1) `remove()` gibt `void` zurück
```c
/* VORHER (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* NACHHER (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` ohne den zweiten Parameter
```c
/* VORHER (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* NACHHER (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` und `strscpy()`
```c
/* VORHER (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* NACHHER (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) Eine Tripless-Thermal-Zone registrieren (reales Beispiel aus [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
```c
static int sec_therm_tz_get_temp(struct thermal_zone_device *tzd, int *temp)
{
    struct sec_therm_info *info = thermal_zone_device_priv(tzd);
    int adc = sec_therm_get_adc_data(info);
    if (adc < 0)
        return adc;
    *temp = convert_adc_to_temper(info, adc) * 100; /* 0,1 °C -> m°C */
    return 0;
}

static const struct thermal_zone_device_ops sec_therm_tz_ops = {
    .get_temp = sec_therm_tz_get_temp,
};

struct thermal_zone_params tzp = {
    .governor_name = "user_space",
    .no_hwmon = true,
};
info->tz = thermal_tripless_zone_device_register("ap-therm", info, &sec_therm_tz_ops, &tzp);
if (!IS_ERR(info->tz))
    thermal_zone_device_enable(info->tz);
```

### 5) `Unknown symbol` in Out-of-Tree-Modulen beheben (`KBUILD_EXTRA_SYMBOLS`)
Wann immer ein Modul in `techpack/samsung/power/` ein Symbol aufruft, das von `sec_core.ko` oder `qcom-soc` exportiert wird, benötigt `modpost` die zugehörigen Symbol-CRCs. Deshalb übergibt [`build.sh`](../build.sh):
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Tipp:** Wenn ein Modul mit `Unknown symbol foo (err -2)` in `dmesg` nicht geladen werden kann, prüfe drei Dinge: (1) Das Anbieter-Modul steht in `modules.load` **weiter vorne**, (2) `foo` wird per `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` aus demselben `Module.symvers`-Build exportiert und (3) bei Drittanbieter-GKI-Images existiert `foo` in [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) mit passender CRC.

---

## 11. Wie man eine Kernel-Panic liest & die exakte C-Zeile findet

Wenn der Kernel abstürzt und `dmesg` oder `/sys/fs/pstore/console-ramoops-0` Folgendes zeigt:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Ermittle die **exakte C-Datei und Zeilennummer** mithilfe der **ungestrippten** Binärdatei (mit Debug-Symbolen):
```bash
# Für einen Absturz im Kern-Kernel (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# Für einen Absturz in einem .ko-Modul (die ungestrippte .ko verwenden, NICHT die gestrippte in out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### Die häufigsten `dmesg`-Fehlercodes entschlüsseln:
- **`-ENOENT (-2)`:** fehlende Firmware-Datei (prüfe `firmware_class.path` in der Cmdline und `/vendor/firmware*`) oder fehlendes Kernel-Symbol (`Unknown symbol`).
- **`-ENOTTY (-25)`:** nicht unterstützter ioctl (z. B. der Grund, warum Samsungs RILD `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` in `af_qrtr.c` benötigte).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** fehlende DTS-Eigenschaft oder Wert außerhalb des gültigen Bereichs.
- **`-EBUSY (-16)`:** Ressourcenkonflikt (z. B. zwei Treiber beanspruchen denselben GPIO/Pinctrl, oder UDC ist belegt).
- **`-EPROBE_DEFER (-517)`:** Treiber wartet auf einen anderen Anbieter (Clock, Regulator, IIO, Bus) — bleibt er dauerhaft zurückgestellt, prüfe `cat /sys/kernel/debug/devices_deferred`!

---

## 12. Langfristige Wartung: Aurora Kernel am Leben erhalten

### Eine neue Kconfig-Option sicher hinzufügen
1. Für Kern-GKI-Optionen (z. B. `CONFIG_THERMAL_STATISTICS=y`) füge sie zu [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) hinzu.
2. Für SM7325-SoC-Moduloptionen füge sie zu [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) hinzu.
3. Teste das Zusammenführen der Konfiguration vor dem Bauen im Trockenlauf:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. In GitHub Actions rotiert jede Änderung unter `arch/arm64/configs/` automatisch den `aurora-base`-Cache-Key und löst einen sauberen GKI-Rebuild aus.

### `oneui` und `aosp` mühelos synchron halten
- Nimm gemeinsame Kernel-/Treiber-Fixes auf **`oneui`** als saubere, fokussierte Commits vor.
- Übertrage sie via `git cherry-pick <hash>` auf **`aosp`** (nur die 11 Dateien aus Abschnitt 6 sollten sich zwischen den Branches unterscheiden).
- Füge bei reinen Dokumentations-Commits (`README.md`, `docs/`) `[skip ci]` in den Commit-Titel ein, damit die CI nicht unnötig Build-Minuten verbraucht.

---

## 13. Striktes `android16-6.12`-GKI-KMI-Engineering (Drittanbieter-AnyKernel3-Support)

Ab **Aurora Kernel v1.9** verfügen sowohl **`oneui`** als auch **`aosp`** über eine vereinheitlichte **100 % strikte `android16-6.12`-KMI-Kompatibilität** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`). Das bedeutet, dass jede einzelne Vendor-`.ko`-Datei in `vendor_boot.img` ausschließlich Symbole importiert, die von Googles eingefrorener `android16-6.12`-ABI exportiert werden — Nutzer können daher offizielle Google-GKI-, **WildKernels**-, **KernelSU-Next**- oder **SUSFS**-`AnyKernel3.zip`-/`Image`-Builds direkt auf `boot.img` flashen, ohne `Unknown symbol`-Fehler zu bekommen.

### Wie Aurora 100 % KMI-Sauberkeit erreicht hat (null Funktionsregressionen)

1. **Toolchain- & CRC-Angleichung:**
   - Nutzt offizielles `android16-6.12`-**`clang-r536225`**, übergibt **`KBUILD_GENDWARFKSYMS_STABLE=1`** und **`-D__ANDROID_COMMON_KERNEL__`** und verifiziert `Module.symvers`-CRCs über [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py).
   - Deaktiviert `CONFIG_RUST_INLINE_HELPERS` in `a73xq_gki.fragment`, sodass `rustup`-Rust 1.82.0 (LLVM 19.1.1) `.o`-Dateien direkt ausgibt, statt LLVM-19.1.1-Bitcode an LLVM-19.0.1-`clang-r536225` zu übergeben (was zuvor `__ashmem_init` zu einer Boot-Panic bei 0,43 s fehlkompilierte).

2. **Alle `__symbol_get()`- / `__symbol_put()`-Aufrufe in `techpack/` eliminiert:**
   - `__symbol_get` / `__symbol_put` werden in strikten GKI-Kernels entfernt. Aurora hat jeden modulübergreifenden Hook durch direkte Push-Registrierung oder arm64-sichere schwache Daten-Initialisierer-Zeiger (`R_AARCH64_ABS64`) ersetzt:
     - `msm_drm` ↔ `dev_ril_bridge`: `msm_drm` exportiert `ss_a52_drb_set_registrar()`, und `dev_ril_bridge_init()` übergibt `register_dev_ril_bridge_event_notifier`.
     - `sec_common_fn` ↔ `vbus_notifier`: `sec_common_fn` exportiert `sec_input_vbus_bind_ops()`, und `vbus_notifier_init()` übergibt die VBUS-Notifier-Ops (wobei der Modus zur Ladegerät-Störungsunterdrückung erhalten bleibt).
     - `adsp_factory_dlkm` ↔ `sec_vibrator`: lädt `sec_vibrator.ko` + `dc_vibrator.ko` unmittelbar vor `adsp_factory_dlkm.ko` für eine direkte Anbindung.
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`: bindet `sched_set_boost()` über einen schwachen `R_AARCH64_ABS64`-Zeiger (`sched-walt.ko` wird früher in den First-Stage-Seeds geladen).

3. **Alle 15 verbliebenen Nicht-KMI-Symbole in 7 Modulen ersetzt:**
   - `msm_kgsl.ko`: greift auf Devfreq `governor`/`available_governors` über das KMI-exportierte `kernfs_find_and_get()` + `sysfs_ops` statt über `filp_open`/`kernel_read`/`kernel_write` zu.
   - `adsp_factory_dlkm.ko`: implementiert `filp_open`/`vfs_read`/`vfs_write` in `compat612.h` über KMI-exportierte `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` (mit `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`).
   - `a52sxq_bwcompat.ko`, `a52sxq_dsp_boot.ko`, `a52sxq_vrr_state.ko`: inlined `kernfs_get()` und `kobject_get_unless_zero()`; ersetzt `device_reprobe()` durch KMI-exportiertes `device_release_driver()` + `device_attach()`.
   - `sdfat.ko`: inlined `vfs_parse_fs_param_source()` und erstellt den Ziel-`fs_context` über `put_fs_context()` / `module_put()` + `init_fs_context`.
   - `platform_dlkm.ko`: inlined `snd_power_wait()` mithilfe von `snd_power_ref`/`unref`/`get_state`.

4. **Bootargs-Spiegelung für 2048-Byte-Drittanbieter-GKI-Images ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)):**
   - Samsungs ABL hängt ca. 2,6 KiB an `androidboot.*`-Parametern hinter die DTB-/Vendor-Cmdlines (insgesamt ca. 3,6 KiB). Standard-Drittanbieter-GKI-Images verwenden `COMMAND_LINE_SIZE=2048` und schneiden `/proc/cmdline` ab, wodurch `ro.boot.em.model`, `ro.boot.rp` (von `wifi_firmware.rc` für die WPSS-WLAN-Firmware benötigt) und `ro.boot.bootloader` verloren gehen (was `sm7325-common` libinit auf A52s zurückfallen lässt).
   - `a52sxq_dsp_boot.ko` liest während `first_stage_init` die ungekürzten Live-Device-Tree-`/chosen/bootargs` aus und spiegelt jedes `androidboot.<key>=<val>` mithilfe KMI-exportierter OF-APIs (`of_chosen`, `of_find_node_opts_by_path`, `of_get_property`, `of_get_child_by_name`, `of_add_property`) nach `/firmware/android/<key>`, sodass Second-Stage-`init` jede `ro.boot.*`-Eigenschaft sauber befüllt.

5. **Out-of-Tree-KMI-sauberes exFAT (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)):**
   - Paketiert Auroras gepatchtes `fs/exfat` (`exfat_dir_readahead` + `blk_start_plug`) als KMI-sauberes Vendor-Modul, das vor `sdfat.ko` in `first_stage_init` geladen wird.
   - Bei `module_init()` meldet es das eingebaute ungepatchte GKI-`exfat`-Dateisystem ab und registriert sich selbst als `exfat` (mit eigenen SLUB-Cache-Namen zur Vermeidung von Kollisionen), was schnelles Durchsuchen von SD-Karten-Verzeichnissen auch auf Drittanbieter-AnyKernel3-GKI-Images garantiert.

6. **Automatisiertes CI- & Packaging-Audit ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)):**
   - Läuft automatisch in `package-zip.sh` und GitHub Actions und prüft jede paketierte `.ko`-Datei in exakter `modules.load`-Reihenfolge gegen [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg).

### Kompatibilitätsmatrix für Drittanbieter-AnyKernel3-GKI-Images
| Ziel | Status | Hinweise |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **Stabil** | Verifiziert mit Drittanbieter-`android16-6.12`-GKI-Images (z. B. `android16-6.12 KMI 7` via AnyKernel3). |
| **`oneui` (One UI 9)** | **Verifiziert** | Funktioniert sowohl mit Auroras `boot.img` als auch mit Drittanbieter-`android16-6.12`-AnyKernel3-GKI-Images. |
| **`oneui` (One UI 8)** | **Auroras `boot.img` behalten** | Auroras eigener `oneui`-Build läuft unter One UI 8 sauber, während Drittanbieter-AnyKernel3-GKI-Images unter One UI 8 bei der Boot-Animation hängen bleiben. |
| **Nicht eingefrorene LTS / andere Hauptversionen** | **Nicht unterstützt** | Nicht eingefrorene LTS-Builds (z. B. `6.12.117 LTS`) oder andere Hauptversionen (z. B. `6.18-android17`) brechen `module_layout`- / KMI-Symbol-CRCs während `first_stage_init`. |

Mit diesem vollständigen End-to-End-Engineering-Handbuch kann jeder Linux 6.12 auf dem Galaxy A73 5G vollkommen eigenständig verstehen, debuggen und weiterentwickeln!

---

## 14. Wie Samsung One UI (8 & 9) & Biometrie stabil auf Linux 6.12 GKI laufen

Eine häufige Frage von Kernel-Entwicklern lautet: *„Wie können Samsung One UI, Knox/Systemdienste und der optische Fingerabdrucksensor unter Linux 6.12 stabil funktionieren, obwohl das Gerät mit Linux 5.4 und proprietären Vendor-Blobs ausgeliefert wurde?“*

### 1. Offene GPL-Samsung-Kerneltreiber vs. Proprietäre Userspace-Blobs
- **Samsungs Kerneltreiber sind Open Source (GPLv2):** Samsung veröffentlicht den gesamten C-Quellcode unter `opensource.samsung.com`. Aurora nutzt keine vorkompilierten `.ko`-Binärdateien — alle Samsung-Treiber (`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`) wurden in C von Linux 5.4 auf die Linux-6.12-APIs portiert (ohne `symbol_get()`) und als Out-of-Tree-Module in `vendor_boot.img` eingebunden.
- **Warum proprietäre HALs weiterlaufen:** Vendor-HALs (`/vendor/lib64/*`) laufen im **Userspace**, Firmwares (`a660_gmu.bin`, Modem, ADSP, WCN6750, Venus) auf **Koprozessoren** und Trusted Apps (Keymaster, Gatekeeper, Biometrie) in der **TrustZone**. Sie kommunizieren ausschließlich über **`/sys`-, `/dev`- und `ioctl`-ABIs** mit dem Kernel — solange diese identisch zu 5.4 bleiben, läuft One UI 8 & 9 nativ und absturzfrei.

### 2. One-UI-Kompatibilitätsmodule (`techpack/samsung/oneui/`)
Beim `first_stage_init` geladen (und bei `aosp`-Builds für `ONEUI_ONLY`-Module automatisch übersprungen):
- **`freecess.ko`** (One-UI-App-Freezer), **`sdp_dek.ko`** (Knox SDP für `vold`), **`sec_argos.ko`**, **`input_booster.ko`**, **`cpufreq_limit.ko`** (inkl. Nearest-Frequency-Matching auf `gpu_max_clock` für SSRM/HyPer), **`a52sxq_vrr_state.ko`** (120 Hz VRR), **`sec-battery.ko`** (`s2mu106` + `sm5451`), **`ufs_sec_sysfs.ko`**, **`blk_sec_stats.ko`**, **`exfat_aurora.ko` / `sdfat.ko`** und **`hid-samsung.ko`**.

### 3. Optische Fingerabdruck-Biometrie & 5.4-TrustZone-Brücke
Vier Schichten greifen ineinander, ohne die Werks-TrustZone anzutasten:
1. **TZ-/TEE-Brücke (`techpack/secure/`):** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`** (übersetzt Legacy-ION-Puffer in Linux-6.12-DMA-BUF-Heaps) + `qcom_scm a52_no_shm_bridge=1`.
2. **Sensor & Samsung-Sysfs:** `fingerprint.ko` (Goodix GW9558X) + `fingerprint_sysfs.ko` (`/sys/class/fingerprint/*`).
3. **Display-HBM (`techpack/display/`):** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` steuern den optischen HBM-Modus über alle 4 AMOLED-Panels.
4. **UFS Inline-Kryptografie (`ICE_RAW=1`):** `qcom_ice a52_no_hwkm=1` und `ufshcd_crypto_qti a52_raw_keys=1` für FBE `/data`.

### 4. Samsung-Boot-, RIL- & Speicher-Besonderheiten
- **`COMMAND_LINE_SIZE=4096`** + `/chosen/bootargs` → `/firmware/android`-Spiegelung (`a52sxq_dsp_boot.ko`), **PROCA-Header-Magic (`0xecefecef` bei `Image+0x28`)**, QRTR-Ioctl **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`** (One-UI-Erststart-IMEI-Fix) sowie natives **Linux 6.12 Multi-zRAM + Writeback** (`zsmalloc.ko` + `zram.ko`).

---

## 15. Credits & Danksagungen (`a52s` / `a52sxq` & SM7325-Grundlage)

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G (`a52sxq`) Linux-6.12-Bring-up-Fundament und alle `a52*`- / `a52sxq*`-Komponenten.
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS-`sm7325`- / `a73xq`-AOSP-Kernel & UDFPS/HBM-Anpassungen.
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel-SM7325-Referenz.
- [**@utkustnr**](https://github.com/utkustnr) — MCK-Referenz.
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA.
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora-Kernel-Portierung für das Galaxy A73 5G (`a73xq`), strikte GKI-KMI-Arbeit und Pflege.
