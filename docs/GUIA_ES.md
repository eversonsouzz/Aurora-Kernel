# Guía Definitiva: Cómo Traer, Entender y Compilar Linux 6.12 en Galaxy A73 5G (`a73xq` — Aurora Kernel)

Este documento reúne **todos los detalles técnicos** de cómo **Aurora Kernel v2.1 (Linux 6.12.97)** fue portado, endurecido para compatibilidad estricta con GKI KMI y compilado para el **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — tanto para **One UI (One UI 8 y 9)** como para **AOSP / LineageOS** (verificado en **Axion Android 16** y **LineageOS 24 / Android 17**).

Está escrito para que **cualquier persona** pueda aprender, reproducir, modificar y depurar todo **paso a paso y de forma independiente**.

---

## 1. ¿Cómo puede un teléfono de 2022 (Linux 5.4) ejecutar Linux 6.12?

El Galaxy A73 5G usa el SoC **Qualcomm Snapdragon 778G (`SM7325` / nombre en clave `yupik`)**, que salió de fábrica con **Linux 5.4**. Llevar un teléfono directamente de 5.4 a 6.12 desde cero suele ser casi imposible — lo que lo hace posible en SM7325 es su chip hermano IoT:

- Qualcomm fabrica el chip industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, que comparte prácticamente el **mismo silicio** que el Snapdragon 778G (`SM7325`).
- Al contar con soporte IoT a largo plazo, Qualcomm (**CodeLinaro / CLO**) mantuvo sus drivers oficiales de SoC hasta **Linux 6.12**.
- Aurora Kernel combina **3 pilares**:
  1. **Núcleo GKI:** Google Android Common Kernel (**ACK `android16-6.12-2026-12_r7`**, Linux `6.12.97`, KMI 7), alineado con el KMI estricto de `android16-6.12` (`gki/aarch64/abi.stg`).
  2. **Drivers del SoC (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + árboles `techpack/` de Qualcomm (GPU Adreno 642L, Display MSM DRM, Cámara Spectra, Audio Bolero/Q6, Video Venus, Wi-Fi/BT WCN6750, Módem DataIPA/RMNET y SecureMSM).
  3. **Drivers de placa del Galaxy A73 5G (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (cargador/fuelgauge/MUIC/USB-PD/LEDs), pantalla táctil Synaptics S3908 (con modo de rechazo de ruido de cargador VBUS), los 4 paneles AMOLED del A73, huella óptica Goodix GW9558X, amplificadores estéreo Cirrus Logic CS35L41, NFC NXP PN547, vibrador, sensores ADSP y `exfat_aurora.ko`.

> [!NOTE]
> **¿Por qué el repositorio no incluye 1,3 millones de commits de Linux?**
> El historial completo de Git de Linux + ACK 6.12 supera los **4 GB**, choca con los límites de push/pack de GitHub y hace que clonar en Termux y CI sea muy lento. Por eso Aurora parte de **4 commits base limpios por capas** (`ACK 6.12.81` → `qcom-soc` → `techpack/*` de Qualcomm → drivers/DTS del A73 + `build.sh` + CI), y cada cambio posterior tiene historial normal por commit.

---

## 2. Hoja de Ruta Completa: Cómo Hacer el Bring-up de Linux 6.12 Desde Cero (7 Fases)

Si quieres aprender a **traer Linux 6.12 a un dispositivo Qualcomm/Samsung 5.4 desde el día uno**, sigue estas 7 fases reales de ingeniería:

### Fase 1 — Encontrar una base Linux 6.12 para el SoC
- Comprueba si tu SoC (o un chip IoT hermano) tiene soporte oficial 6.12 en Qualcomm CLO (para SM7325: **QCM6490 / `yupik-iot`**).
- Obtén **Google ACK `android16-6.12`**, el árbol **CLO `qcom-soc` 6.12** y su fragmento de configuración de vendor (`lahaina_perf.fragment`).

### Fase 2 — Aplicar parches mínimos en el núcleo ACK (¡mantener GKI limpio!)
En Aurora Kernel el núcleo ACK permanece casi intacto para preservar la compatibilidad estricta con GKI `android16-6.12` (por eso **KernelSU LKM** y las imágenes GKI `AnyKernel3` de terceros funcionan de fábrica sin ningún parche in-tree). Solo viven 2 cambios en el núcleo dentro del `Image` propio de Aurora:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): ajustar `COMMAND_LINE_SIZE` a **`4096`** — el bootloader ABL de Samsung añade ~3,2 KiB de argumentos de arranque; el valor por defecto `2048` de Linux los trunca. *(Para imágenes GKI de terceros de 2048 bytes, `a52sxq_dsp_boot.ko` también refleja `/chosen/bootargs` sin truncar en `/firmware/android` — consulta la Sección 13).*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): optimización de lectura anticipada de directorios exFAT (`readahead`) + `blk_start_plug` para un listado rápido de carpetas en tarjetas SD sobre almacenamiento Android/Samsung. *(Para imágenes GKI de terceros sin parchear, Aurora también incluye el módulo out-of-tree limpio para KMI **`exfat_aurora.ko`** — consulta la Sección 13).*

### Fase 3 — Compilar GKI limpio (`out/gki`) + Staging de `qcom-soc` (`out/lahaina`)
- Configura la toolchain exacta de `android16-6.12` (**`AOSP Clang r536225`**, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Compila `Image` + `Module.symvers` en `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`) con **`KBUILD_GENDWARFKSYMS_STABLE=1`** y **`-D__ANDROID_COMMON_KERNEL__`**, y desactiva `CONFIG_RUST_INLINE_HELPERS` (evita la compilación errónea entre el bitcode LLVM 19.1.1 de `rustc` y LLVM 19.0.1 de `clang` en `__ashmem_init`).
- Ejecuta el **staging de `qcom-soc`** (`ensure_soc_staging()` en `build.sh`): copia `drivers/`, `net/` y archivos de `techpack/qcom-soc/common_sources.bzl` en `out/soc-repo-staging`, superpone `techpack/qcom-soc/` y aplica **3 diffs de compatibilidad**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configura `out/lahaina` con `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, compila los módulos del SoC SM7325 y genera `yupik.dtb` con símbolos (`DTC_FLAGS=-@`).

### Fase 4 — Ensamblar el Device Tree (DTB + DTBO) y puentes de firmware 5.4 → 6.12
- Extrae el DTB/DTBO stock del teléfono y organiza los nodos de placa por subsistema en `arch/arm64/boot/dts/samsung/a73xq/`.
- Valida siempre los overlays con `fdtoverlay` y `ufdt-host/check.sh` (simula la validación del ABL de Samsung **antes** de flashear).
- Aplica los ajustes de puente para firmware 5.4 (detallados en la Sección 5 y la Sección 9).

### Fase 5 — Primer Arranque (First-Stage Mount + Consola)
- **Regla de oro del bring-up:** ¡nunca intentes levantar cámara, audio y Wi-Fi el primer día!
- Coloca en el ramdisk de primera etapa de `vendor_boot` solo los módulos mínimos necesarios para montar UFS (`/system`, `/vendor`, `/data`) y llegar a ADB: relojes (`clk_qcom`, `gcc_sc7280`), reguladores, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` y PON/watchdog.
- Si hace panic antes de ADB, extrae `/sys/fs/pstore` o `sec_log` desde TWRP.

### Fase 6 — Portar los drivers de placa (`techpack/`) un subsistema a la vez
Una vez que el teléfono arranca y tienes acceso a `dmesg` + `logcat`, levanta los subsistemas en este orden:
1. **Display + Touch** (salida visual + interacción + rechazo de ruido del cargador VBUS).
2. **Energía / Batería / USB** (S2MU106 + SM5451 + `sec-battery` + puente extcon `a52sxq_usb_glue` → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Video (`msm-vidc` con `.mdt`) + Audio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Módem (`dataipa`, `datarmnet`, `dev_ril_bridge`, ioctl QRTR SSR)**.
5. **Cámara (Spectra 6.12) + Huella óptica (Goodix GW9558X) + NFC (PN547) + Sensores (ADSP)**.

> [!TIP]
> **Cambios de API de drivers más comunes de Linux 5.4 → 6.12 que encontrarás al portar:**
> - `platform_driver.remove` e `i2c_driver.remove` ahora devuelven `void` (no `int`).
> - `i2c_driver.probe` recibe solo `(struct i2c_client *)` (sin `const struct i2c_device_id *`).
> - `class_create("name")` ya no recibe `THIS_MODULE`.
> - `strlcpy()` fue eliminado → reemplázalo por `strscpy()`.
> - El antiguo `of_get_named_gpio` → migra a `gpiod` o a helpers actualizados.
> - Zonas térmicas sin puntos de disparo (*tripless*) → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.
> - Los módulos estrictos con GKI KMI deben evitar `__symbol_get()`/`__symbol_put()` e importar `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` cuando sea necesario (consulta la Sección 13).

### Fase 7 — Adaptaciones de ROM, Auditoría KMI Estricta, Script Único de Compilación y CI
- Mantén las diferencias entre One UI y AOSP mínimas y acotadas (¡solo 11 archivos entre ambas ramas!).
- Audita automáticamente cada `.ko` empaquetado contra `gki/aarch64/abi.stg` mediante `scripts/aurora/check-kmi-modules.py`.
- Envuelve todas las etapas en un único `build.sh` reproducible y conecta GitHub Actions (`.github/workflows/build.yml`) con caché por etapa y publicación automática en **GitHub Releases**, **GitHub Actions Artifacts** y **Gofile**.

---

## 3. Arquitectura GKI 2.0 y Mapa Completo de las 14 Etapas de `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 etapas de módulos out-of-tree techpack/ (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (ajustes DTB + DTBO ufdt + check-kmi-modules.py + ramdisk + ZIP TWRP)"]
```

### Archivos de configuración (por qué no existe un único `a73xq_defconfig` monolítico)
| Archivo | Propósito |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Base oficial GKI de Google (se mantiene intacta). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Ajustes GKI de Aurora (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, ZRAM por defecto en LZ4, `CONFIG_THERMAL_STATISTICS=y`, `# CONFIG_RUST_INLINE_HELPERS is not set` para evitar el panic de `__ashmem_init` entre LLVM 19.1.1 y 19.0.1). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Activa los módulos del SoC SM7325 (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) únicamente en `out/lahaina`. |

### Cada etapa de [`build.sh`](../build.sh) en orden de dependencias
1. **`gki`** — Compila el `Image` GKI de Linux 6.12 + módulos GKI (`out/gki`) con `clang-r536225`, `KBUILD_GENDWARFKSYMS_STABLE=1` y `-D__ANDROID_COMMON_KERNEL__`, coincidiendo con los CRCs oficiales del KMI `android16-6.12` (`scripts/aurora/check-kmi.py`).
2. **`config`** — Fusiona `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` con `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, ejecuta `modules_prepare` y enlaza `Module.symvers`/`vmlinux` desde `out/gki` hacia `out/lahaina`.
3. **`soc`** — Prepara `out/soc-repo-staging` (con los 3 parches) y compila los módulos `qcom-soc` del SM7325 (incluyendo `af_qrtr.c` con el ioctl de SSR del módem `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` de Samsung).
4. **`dtbs`** — Compila el `yupik.dtb` base (`DTC_FLAGS=-@`).
5. **`collect`** *(e `hydrate` para CI con caché)* — Recolecta `Image`, `yupik.dtb`, módulos sin símbolos de depuración (*stripped*) y `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (los 4 paneles AMOLED del A73, exporta `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L, acceso devfreq limpio para KMI mediante `kernfs_find_and_get`).
8. **`touch`** — `sec_core` (con `SEC_INPUT_VBUS=1` y `sec_input_vbus_bind_ops()`) + Synaptics S3908 (modo de rechazo de ruido de cargador) + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko` (con respaldo regulatorio de 5 GHz para códigos de país no soportados como `SY` → `AE`, y concurrencia desbloqueada de Wi-Fi 5 GHz + Zona Wi-Fi).
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (aplica [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) y [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) de forma nativa en espacio de kernel sin denegaciones SELinux, y refleja `androidboot.*` de `/chosen/bootargs` en `/firmware/android` durante `first_stage_init`).
11. **`power`** — Pila completa de energía del A73 (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, cargador, pmeter, fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (puente extcon hacia `dwc3-msm`), `usb_notify_layer` (envía las operaciones del notificador VBUS a `sec_common_fn`), `sec_thermistor` (sysfs de Samsung + zonas térmicas `ap-therm`/`pa-therm`/`wf-therm`), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (cargador de firmware dividido `.mdt`).
14. **`fingerprint`** — Huella óptica bajo pantalla Goodix GW9558X.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (envía el notificador DRB a `msm_drm`).
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko` (envoltorio VFS limpio para KMI + enlace directo con `sec_vibrator`).
18. **`oneui`** — Módulos de compatibilidad One UI + **`exfat_aurora.ko`** (driver exFAT out-of-tree limpio para KMI con lectura anticipada de directorios + `blk_start_plug`) + `ntfs3.ko` nativo de Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Ejecuta `scripts/aurora/package-zip.sh` (incluyendo la auditoría KMI estricta mediante `scripts/aurora/check-kmi-modules.py`).

---

## 4. Inventario Completo del Device Tree del A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| Archivo | Qué configura |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Overlay principal de placa fusionado dentro de `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | DTBO final de placa empaquetado en `dtbo.img` (emparejado por `qcom,board-id` del ABL). |
| `a73xq-power.dtsi` | PMICs S2MU106 + SM5451, tablas de batería, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` y pines ADC (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 variantes de firmware según `lcd_id`, `support_fod`, `support_vrr`, `support_vbus_notifier` (`support_dex_mode` solo en `oneui`). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | Los 4 paneles AMOLED del A73, relojes DSI y ajustes de SDE/HBM. |
| `a73xq-audio.dtsi` | Amplificadores estéreo Cirrus Logic CS35L41 (`18-0040`, `18-0041`) + enrutamiento Bolero/WCD938x. |
| `a73xq-camera.dtsi` | Los 6 sensores de cámara (108 MP + OIS + PMIC S2MPB03). |
| `a73xq-fingerprint.dtsi` | Sensor óptico bajo pantalla Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) y Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NFC NXP PN547, motor háptico DC y ajustes de red Argos. |

---

## 5. Pipeline de Empaquetado en 6 Pasos ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel `Image`:** verifica `COMMAND_LINE_SIZE=4096` en `System.map`.
2. **DTB fusionado del A73 (`vendor_boot.dtb`):**
   - Fusiona `a73xq-bringup-overlay.dtbo` dentro de `yupik.dtb`.
   - Ejecuta [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (elimina SCMI `protocol@80`/`81` para que `qcom-pmu-lib`/`memlat` corran en modo AP; corrige el offset L3 EPSS `0x0920` → `0x90`).
   - Ejecuta [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (establece `THERMAL_NO_LIMIT = 0xffffffff`).
   - Ejecuta `ipa-iova-fix.sh` (ajuste de IOVA para IPA).
   - Inyecta en `/chosen/bootargs` **`android_arch_task_struct_size=512`** (obligatorio para que WALT no corrompa `task_struct` y provoque bootloop), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **DTBO con padding (`dtbo.img`) + Validación ABL (`ufdt-host/check.sh`):**
   - Aplica padding al DTBO y ejecuta el mismo verificador de overlays `libufdt` usado por el ABL de Samsung/Qualcomm para detectar overlays rotos antes de flashear.
4. **Cmdline de vendor (`vendor-cmdline.txt`) y Ramdisk Base Limpio:**
   - El `vendor_boot-base.img` base tiene **94 módulos heredados muertos de 5.4.302 eliminados** (reduciéndose de 8,00 MB a 1004 KB mientras preserva `header_version=3`, `first_stage_ramdisk/fstab.qcom` y los 4 firmwares táctiles de Synaptics S3908).
   - Configura `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `androidboot.a52sxq.k612vb=1` (requerido por `netbpfload.rc` de One UI para que se ejecute el `netbpfload` de Tethering APEX en lugar del `netbpfload_a52b` de 5.4, evitando `netd1shot-fail`), `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
   - En **`aosp`**, también pasa **`androidboot.verifiedbootstate=orange`** para que `init` reconozca el dispositivo desbloqueado (sobrescribiendo el `androidboot.verifiedbootstate=` vacío del ABL de Samsung) y cargue `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`), corrigiendo `netd1shot-fail` en LineageOS 24 / Android 17.
5. **Ramdisk de módulos de primera etapa (`first-stage.py` + `a52boot`) + Auditoría KMI Estricta (`check-kmi-modules.py`):**
   - Resuelve el orden exacto de `depmod`/`modules.load` para módulos de primera y segunda etapa (cargando `exfat_aurora.ko` antes de `sdfat.ko`, y `sec_vibrator.ko` + `dc_vibrator.ko` antes de `adsp_factory_dlkm.ko`).
   - Ejecuta [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) sobre **cada `.ko` empaquetado** frente a [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) (símbolos + CRCs en el orden exacto de `modules.load`) — haciendo fallar la compilación inmediatamente si se cuela cualquier símbolo fuera del KMI.
   - En la rama **`aosp`**, empaqueta [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) dentro del ramdisk de `vendor_boot` (`ext4`/`f2fs`/`erofs`, sin AVB).
6. **ZIP directo para TWRP (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Usa la herramienta Rust `a52boot` + `detzip.py` para generar un ZIP flasheable determinista para TWRP en `out-aurora/` + `SHA256SUMS`.

---

## 6. Diferencias Exactas Entre `oneui` y `aosp` (¡Solo 11 Archivos!)

| Archivo | Qué cambia en la rama `aosp` (verificado en **Axion Android 16** y **LineageOS 24**) |
| --- | --- |
| [`build.sh`](../build.sh) | Cambia el `FLAVOR` por defecto de `oneui` a `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Exponen el sysfs `fod_pressed` + `sysfs_notify()` que espera el sensor UDFPS de LineageOS/AOSP. |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | Emite `KEY_BLACK_UI_GESTURE` (`0x1c7`) **únicamente** para `SPONGE_EVENT_TYPE_SINGLE_TAP`, eliminando vibraciones hápticas espurias al tocar el área de huella con el teléfono desbloqueado en AOSP/Axion. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Restablece `vdd->finger_mask` y `finger_mask_bl_level` en `ss_panel_off_post()` para que HBM nunca se quede atascado al apagar la pantalla. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Elimina `support_dex_mode;` para no registrar `sec_touchpad` (`INPUT_PROP_POINTER`) en AOSP, quitando el puntero de ratón en la pantalla de bloqueo tras el arranque (se mantiene en `oneui` para DeX). |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | Activa un `input_boost` WALT de 80 ms (`1152000` silver / `1228800` gold) y `walt/boost = 0` neutro en `policy4`/`policy7` en AOSP (One UI utiliza el Touch Booster de Samsung en su lugar). |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | Empaqueta [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) y define `androidboot.verifiedbootstate=orange` para que cargue `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`), corrigiendo `netd1shot-fail` en LineageOS 24. |

### Mejoras compartidas integradas en ambas ramas (`oneui` y `aosp`)
- **GKI KMI `android16-6.12` estricto unificado:** todos los módulos de vendor superan `check-kmi-modules.py` frente a `gki/aarch64/abi.stg`, permitiendo usar directamente imágenes GKI `AnyKernel3` de terceros (Google GKI, WildKernels, KernelSU-Next, SUSFS) — consulta la Sección 13 para todos los detalles.
- **`exfat_aurora.ko`:** driver exFAT out-of-tree limpio para KMI con lectura anticipada de directorios + `blk_start_plug`, que reemplaza al `exfat` GKI integrado sin parchear en `first_stage_init` para que el listado de carpetas de la tarjeta SD siga siendo rápido tanto en One UI como en AOSP incluso con imágenes GKI de terceros.
- **Espejo `/chosen/bootargs` → `/firmware/android` (`a52sxq_dsp_boot.ko`):** recupera `ro.boot.em.model`, `ro.boot.rp`, `ro.boot.bootloader` y la selección de firmware Wi-Fi WPSS cuando imágenes GKI de terceros truncan `/proc/cmdline` a `COMMAND_LINE_SIZE=2048`.
- **Ioctl QRTR SSR del módem ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)):** implementa `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) de Samsung usando `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` exportado por el KMI sobre `qcom,yupik-modem-pas`, corrigiendo `RADIO_UNAVAILABLE` (IMEI/banda base ausentes) durante el primer arranque de One UI tras Format Data / preconfiguración CSC.
- **Respaldo de código de país Wi-Fi 5 GHz (`qcacld-3.0`):** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) y [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) recurren a `AE` ante códigos de país no soportados (como `SY`) para mantener habilitado el Wi-Fi de 5 GHz.
- **Concurrencia Wi-Fi 5 GHz + Zona Wi-Fi (`qcacld-3.0`):** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) ignora `skip_6g_and_indoor_freq_scan=1` del `WCNSS_qcom_cfg.ini` de fábrica (`skip_6g_and_indoor_freq = false`) y [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) conserva el tiempo de escucha pasivo concurrente (110 ms) en WCN6750 no-DBS, manteniendo visibles y utilizables a máxima velocidad las redes Wi-Fi 5 GHz indoor/DFS con la Zona Wi-Fi (SoftAP) activa.
- **Rechazo de ruido del cargador VBUS en Synaptics S3908:** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` conecta `DC_ENABLE_CHARGER_CONNECTED` mediante `sec_input_vbus_bind_ops()`, corrigiendo toques fantasma durante la carga (`nlvl=255`).
- **`CONFIG_THERMAL_STATISTICS=y`** en `vendor/a73xq_gki.fragment` (estadísticas para Thermal HAL / `dumpsys thermalservice`).
- **Zonas térmicas estándar (`ap-therm`, `pa-therm`, `wf-therm`)** registradas directamente dentro de [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (cero conflictos de pinctrl en DTS, sysfs de One UI intacto).
- **VoIP `VOIP_MAX_Q_LEN`** en [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, asignación dinámica por llamada).
- **USB/MTP/ADB (`a52sxq_usb_glue`):** `dwc3-msm` crea `/sys/class/udc/a600000.dwc3` dinámicamente al conectar el cable (`EXTCON_USB=true`); ver `/sys/class/udc` vacío cuando está desconectado es el comportamiento esperado.
- **KernelSU (LKM):** funciona limpiamente de fábrica porque `Image` es GKI 6.12.97 sin modificaciones.

---

## 7. Cómo Compilar Desde Cero (Local o GitHub Actions)

### Prerrequisitos del host (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Toolchains requeridas:
- **AOSP Clang `clang-r536225`** *(toolchain oficial de `android16-6.12` acorde con `build.config.constants`)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`** con el target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Atajo más sencillo: haz un fork del repositorio y ejecuta [`.github/workflows/build.yml`](../.github/workflows/build.yml) en GitHub Actions — descarga automáticamente todas las toolchains, almacena en caché cada etapa, ejecuta la auditoría KMI estricta y publica el ZIP flasheable para TWRP en **GitHub Releases**, **GitHub Actions Artifacts** y **Gofile**).*

### Comandos de Compilación Local
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Compilación completa + ZIP para TWRP (AOSP o One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Recompilación incremental rápida de una sola etapa + reempaquetado ZIP (ej., power, touch, audio):
./build.sh power zip
```

---

## 8. Lista de Depuración en el Dispositivo (Termux + Root)

| Síntoma | Comando en Termux (`su`) | Qué comprobar |
| --- | --- | --- |
| **Fallo de driver / problema de arranque** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Busca `probe failed`, `-ENOENT` (firmware faltante), `Unknown symbol` o `Call trace`. |
| **Puntero de ratón / tacto extraño** | `su -c 'getevent -lp'` | Busca dispositivos con `INPUT_PROP_POINTER` (ej., `sec_touchpad`) o `REL_X`/`BTN_MOUSE`. |
| **Batería / térmica** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Verifica las temperaturas (`AP`, `PA`, `BAT`), `capacity` y `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Con el USB conectado, debe mostrar `a600000.dwc3` y `mtp,adb`. |
| **Bootargs GKI de 3.º / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | Verifica que `exfat_aurora` esté cargado y que `/firmware/android` refleje `em.model`, `rp` y `bootloader`. |
| **Ajuste de touch boost WALT** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Prueba el touch boost en vivo sin recompilar. |
| **Cámara / Sensores / Audio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Confirma las 6 cámaras (`0..4, 54`), 33 sensores + UDFPS y `lahaina-yupikidp-snd-card`. |

Con este mapa completo (**base QCM6490/ACK → parches mínimos en el núcleo → `build.sh` de 14 etapas → DTS + puentes 5.4→6.12 → One UI vs AOSP → depuración en dispositivo**), profundicemos ahora en la **mecánica de ingeniería de bajo nivel** para que domines de verdad cada capa del bring-up de Linux 6.12.

---

## 9. Anatomía del Arranque del Galaxy A73 5G (ABL → Linux 6.12 → Android)

Entender **qué ocurre en los primeros segundos tras pulsar Power** es lo que separa adivinar de hacer ingeniería real de kernel:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Lee boot.img (Image + PROCA magic en 0x28)"]
    A --> C["Lee vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Lee dtbo.img (a73xq-realboot-dtbo.dtbo emparejado por board-id)"]
    B --> E["2. ABL aplica DTBO sobre DTB (libufdt) y concatena las cmdlines"]
    C --> E
    D --> E
    E --> F["3. Salta al Image de Linux 6.12 (GKI limpio o AnyKernel3 de terceros)"]
    F --> G["4. First-Stage Init (carga módulos del ramdisk, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot refleja /chosen/bootargs -> /firmware/android; monta /data (claves ICE raw)"]
    H --> I["6. Second-Stage Init (carga techpack/*.ko + lee ro.boot.* desde el DT)"]
    I --> J["7. HALs de Android, SurfaceFlinger, Zygote -> Pantalla de Inicio"]
```

### Los 5 "Secretos" Sin los Cuales un Samsung 5.4 No Arranca Linux 6.12
Están configurados en [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) y en `modules.options` dentro del ramdisk:

| Ajuste | Ubicación | Por qué es obligatorio |
| --- | --- | --- |
| **PROCA Magic (`0xecefecef` en offset `0x28`)** | Cabecera cruda de `Image` (`PROCA_MAGIC=1`) | El ABL de Samsung comprueba estos 4 bytes en la cabecera ARM64 del kernel; sin ellos puede rechazar o fallar el arranque. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | El firmware TrustZone (TZ) de la era 5.4 no implementa el SHM Bridge de 6.12; dejarlo activado provoca fallos/panics de TZ SCM. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **¡Crítico para `/data`!** El firmware 5.4 espera claves raw de ICE (Inline Crypto Engine) en lugar del HWKM de 6.12. Sin esto, `/data` falla al descifrar/montar. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Retiene el sondeo (*probe*) de los drivers de audio/ADSP (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) hasta que el ADSP termine de arrancar, evitando condiciones de carrera en el arranque. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Ajusta el umbral de subida de frecuencia de la GPU Adreno 642L. |

### Cómo `first-stage.py` Construye el Orden de Módulos del Ramdisk
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) resuelve automáticamente qué módulos `.ko` deben vivir dentro del ramdisk de `vendor_boot`:
1. Parte de la lista oficial Lahaina de Qualcomm (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. Elimina los módulos exclusivos de Snapdragon 888 (`SM8350_ONLY`: `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko`, etc.).
3. Añade USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`), botones/GPIOs de PMIC (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`) y `exfat_aurora.ko` (ordenado antes de `sdfat.ko`).
4. Recorre `modules.dep` recursivamente para que `modules.load` **siempre cargue las dependencias antes que sus consumidores**.

---

## 10. Ejemplos Prácticos en C: Portar un Driver 5.4 a Linux 6.12 a Mano

Patrones reales de **antes (Linux 5.4)** frente a **después (Linux 6.12)** que encontrarás constantemente al portar drivers de Samsung/Qualcomm:

### 1) `remove()` devolviendo `void`
```c
/* ANTES (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* DESPUÉS (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` sin el segundo parámetro
```c
/* ANTES (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* DESPUÉS (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` y `strscpy()`
```c
/* ANTES (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* DESPUÉS (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) Registrar una zona térmica *tripless* (ejemplo real de [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
```c
static int sec_therm_tz_get_temp(struct thermal_zone_device *tzd, int *temp)
{
    struct sec_therm_info *info = thermal_zone_device_priv(tzd);
    int adc = sec_therm_get_adc_data(info);
    if (adc < 0)
        return adc;
    *temp = convert_adc_to_temper(info, adc) * 100; /* 0.1°C -> m°C */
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

### 5) Corregir `Unknown symbol` en módulos out-of-tree (`KBUILD_EXTRA_SYMBOLS`)
Siempre que un módulo en `techpack/samsung/power/` llama a un símbolo exportado por `sec_core.ko` o `qcom-soc`, `modpost` necesita los CRCs de esos símbolos. Por eso [`build.sh`](../build.sh) pasa:
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Consejo:** Si un módulo falla al cargar con `Unknown symbol foo (err -2)` en `dmesg`, comprueba tres cosas: (1) que el módulo proveedor aparezca **antes** en `modules.load`, (2) que `foo` esté exportado mediante `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` desde la misma compilación de `Module.symvers`, y (3) si apuntas a imágenes GKI de terceros, que `foo` exista en [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) con un CRC coincidente.

---

## 11. Cómo Leer un Kernel Panic y Encontrar la Línea Exacta de C

Cuando el kernel falla y `dmesg` o `/sys/fs/pstore/console-ramoops-0` muestra:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Localiza el **archivo C y número de línea exactos** usando el binario **sin strip** (con símbolos de depuración):
```bash
# Para un fallo dentro del núcleo del kernel (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# Para un fallo dentro de un módulo .ko (usa el .ko sin strip, NO el de out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### Decodificando los códigos de error más comunes de `dmesg`:
- **`-ENOENT (-2)`:** archivo de firmware faltante (revisa `firmware_class.path` en la cmdline y `/vendor/firmware*`) o símbolo de kernel ausente (`Unknown symbol`).
- **`-ENOTTY (-25)`:** ioctl no soportado (por ejemplo, la razón por la que el RILD de Samsung necesitó `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` en `af_qrtr.c`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** propiedad DTS faltante o valor fuera de rango.
- **`-EBUSY (-16)`:** conflicto de recursos (por ejemplo, dos drivers reclamando el mismo GPIO/pinctrl o UDC ocupado).
- **`-EPROBE_DEFER (-517)`:** el driver está esperando a otro proveedor (reloj, regulador, IIO, bus) — si permanece diferido para siempre, inspecciona `cat /sys/kernel/debug/devices_deferred`.

---

## 12. Mantenimiento a Largo Plazo: Cómo Mantener Vivo a Aurora Kernel

### Añadir una nueva opción de Kconfig de forma segura
1. Para opciones del núcleo GKI (por ejemplo, `CONFIG_THERMAL_STATISTICS=y`), añádelas a [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. Para opciones de módulos del SoC SM7325, añádelas a [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. Haz una prueba en seco de la fusión de configuración antes de compilar:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. En GitHub Actions, cualquier edición bajo `arch/arm64/configs/` rota automáticamente la clave de caché `aurora-base` y dispara una recompilación limpia de GKI.

### Mantener `oneui` y `aosp` sincronizados sin esfuerzo
- Realiza las correcciones compartidas de kernel/drivers en **`oneui`** como commits limpios y enfocados.
- Pórtalas a **`aosp`** mediante `git cherry-pick <hash>` (solo los 11 archivos de la Sección 6 deben diferir entre ramas).
- Para commits exclusivos de documentación (`README.md`, `docs/`), incluye `[skip ci]` en el título del commit para que CI no consuma minutos de compilación innecesariamente.

---

## 13. Ingeniería de GKI KMI `android16-6.12` Estricto (Soporte AnyKernel3 de Terceros)

A partir de **Aurora Kernel v1.9**, tanto **`oneui`** como **`aosp`** cuentan con **compatibilidad KMI `android16-6.12` 100% estricta y unificada** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`). Esto significa que todos y cada uno de los `.ko` de vendor dentro de `vendor_boot.img` únicamente importan símbolos exportados por la ABI congelada `android16-6.12` de Google, permitiendo a los usuarios flashear compilaciones oficiales Google GKI, **WildKernels**, **KernelSU-Next** o **SUSFS** en formato `AnyKernel3.zip` / `Image` directamente sobre `boot.img` sin errores de `Unknown symbol`.

### Cómo Logró Aurora un 100% de Limpieza KMI (Cero Regresiones de Funciones)

1. **Alineación de Toolchain y CRCs:**
   - Usa **`clang-r536225`** oficial de `android16-6.12`, pasa **`KBUILD_GENDWARFKSYMS_STABLE=1`** y **`-D__ANDROID_COMMON_KERNEL__`**, y verifica los CRCs de `Module.symvers` mediante [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py).
   - Desactiva `CONFIG_RUST_INLINE_HELPERS` en `a73xq_gki.fragment` para que Rust 1.82.0 de `rustup` (LLVM 19.1.1) emita `.o` directamente en lugar de pasar bitcode LLVM 19.1.1 a `clang-r536225` con LLVM 19.0.1 (lo que antes compilaba mal `__ashmem_init` provocando un panic al arrancar a los 0,43 s).

2. **Eliminación de Todas las Llamadas `__symbol_get()` / `__symbol_put()` en `techpack/`:**
   - `__symbol_get` / `__symbol_put` se eliminan en kernels GKI estrictos. Aurora reemplazó cada gancho entre módulos por registro directo por empuje (*push*) o punteros de inicialización de datos débiles seguros para arm64 (`R_AARCH64_ABS64`):
     - `msm_drm` ↔ `dev_ril_bridge`: `msm_drm` exporta `ss_a52_drb_set_registrar()` y `dev_ril_bridge_init()` envía `register_dev_ril_bridge_event_notifier`.
     - `sec_common_fn` ↔ `vbus_notifier`: `sec_common_fn` exporta `sec_input_vbus_bind_ops()` y `vbus_notifier_init()` envía las operaciones del notificador VBUS (conservando el modo de rechazo de ruido de cargador).
     - `adsp_factory_dlkm` ↔ `sec_vibrator`: carga `sec_vibrator.ko` + `dc_vibrator.ko` inmediatamente antes de `adsp_factory_dlkm.ko` para enlace directo.
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`: enlaza `sched_set_boost()` mediante puntero débil `R_AARCH64_ABS64` (`sched-walt.ko` se carga antes en las semillas de primera etapa).

3. **Reemplazo de los 15 Símbolos Restantes Fuera del KMI en 7 Módulos:**
   - `msm_kgsl.ko`: accede a `governor`/`available_governors` de devfreq mediante `kernfs_find_and_get()` + `sysfs_ops` exportados por KMI en lugar de `filp_open`/`kernel_read`/`kernel_write`.
   - `adsp_factory_dlkm.ko`: implementa `filp_open`/`vfs_read`/`vfs_write` en `compat612.h` mediante `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` exportados por KMI (con `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`).
   - `a52sxq_bwcompat.ko`, `a52sxq_dsp_boot.ko`, `a52sxq_vrr_state.ko`: hace inline de `kernfs_get()` y `kobject_get_unless_zero()`; reemplaza `device_reprobe()` por `device_release_driver()` + `device_attach()` exportados por KMI.
   - `sdfat.ko`: hace inline de `vfs_parse_fs_param_source()` y construye el `fs_context` destino mediante `put_fs_context()` / `module_put()` + `init_fs_context`.
   - `platform_dlkm.ko`: hace inline de `snd_power_wait()` usando `snd_power_ref`/`unref`/`get_state`.

4. **Espejo de Bootargs para Imágenes GKI de Terceros de 2048 Bytes ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)):**
   - El ABL de Samsung añade ~2,6 KiB de parámetros `androidboot.*` después de las cmdlines del DTB/vendor (~3,6 KiB en total). Las imágenes GKI estándar de terceros usan `COMMAND_LINE_SIZE=2048` y truncan `/proc/cmdline`, perdiendo `ro.boot.em.model`, `ro.boot.rp` (necesario para que `wifi_firmware.rc` elija el firmware Wi-Fi WPSS) y `ro.boot.bootloader` (haciendo que `libinit` de `sm7325-common` caiga en modo A52s).
   - `a52sxq_dsp_boot.ko` lee el `/chosen/bootargs` vivo sin truncar del Device Tree durante `first_stage_init` y refleja cada `androidboot.<key>=<val>` en `/firmware/android/<key>` usando APIs OF exportadas por KMI (`of_chosen`, `of_find_node_opts_by_path`, `of_get_property`, `of_get_child_by_name`, `of_add_property`), de modo que el `init` de segunda etapa puebla limpiamente cada propiedad `ro.boot.*`.

5. **exFAT Out-of-Tree Limpio para KMI (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)):**
   - Empaqueta el `fs/exfat` parcheado de Aurora (`exfat_dir_readahead` + `blk_start_plug`) como un módulo de vendor limpio para KMI cargado antes de `sdfat.ko` en `first_stage_init`.
   - En `module_init()`, da de baja el sistema de archivos `exfat` GKI integrado sin parchear y se registra a sí mismo como `exfat` (usando nombres dedicados de caché SLUB para evitar colisiones), garantizando navegación rápida de directorios en tarjetas SD incluso en imágenes GKI AnyKernel3 de terceros.

6. **Auditoría Automatizada en CI y Empaquetado ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)):**
   - Se ejecuta automáticamente en `package-zip.sh` y GitHub Actions, auditando cada `.ko` empaquetado en el orden exacto de `modules.load` frente a [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg).

### Matriz de Compatibilidad con GKI AnyKernel3 de Terceros
| Objetivo | Estado | Notas |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **Estable** | Verificado con imágenes GKI `android16-6.12` de terceros (ej., `android16-6.12 KMI 7` mediante AnyKernel3). |
| **`oneui` (One UI 9)** | **Verificado** | Funciona tanto con el `boot.img` de Aurora como con imágenes GKI AnyKernel3 `android16-6.12` de terceros. |
| **`oneui` (One UI 8)** | **Mantener `boot.img` de Aurora** | La compilación `oneui` propia de Aurora funciona limpiamente en One UI 8, mientras que las imágenes GKI AnyKernel3 de terceros se quedan congeladas en la animación de arranque en One UI 8. |
| **LTS no congelados / Otras versiones mayores** | **No soportado** | Compilaciones LTS no congeladas (ej., `6.12.117 LTS`) o versiones mayores diferentes (ej., `6.18-android17`) rompen `module_layout` / los CRCs de símbolos KMI durante `first_stage_init`. |

Con este manual de ingeniería de principio a fin, ¡cualquier persona puede entender, depurar y evolucionar Linux 6.12 en Galaxy A73 5G de manera completamente independiente!

---

## 14. Cómo Funcionan Samsung One UI (8 y 9) y la Biometría de Forma Estable en Linux 6.12 GKI

Una pregunta frecuente entre desarrolladores de kernel es: *"¿Cómo funcionan de forma estable Samsung One UI, los servicios de sistema/Knox y el lector óptico de huellas en Linux 6.12 si el teléfono salió de fábrica con Linux 5.4 y blobs propietarios?"*

### 1. Drivers GPL Abiertos de Samsung vs. Blobs Cerrados de Userspace
- **Los drivers de kernel de Samsung no son cerrados:** bajo GPLv2, Samsung publica el código fuente completo en C de sus drivers de kernel (`opensource.samsung.com`). Aurora no utiliza ningún binario `.ko` precompilado: todos los drivers (`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`) se portaron en C de Linux 5.4 a las APIs de Linux 6.12 (`proc_ops`, `class_create`, nuevos timers/folios, hooks limpios de KMI sin `symbol_get()`) y se compilan *out-of-tree* en `vendor_boot.img`.
- **Por qué los HALs propietarios siguen funcionando:** los blobs de `/vendor/lib64/*` corren en **userspace**, los firmwares (`a660_gmu.bin`, módem, ADSP, WCN6750, Venus) corren en **coprocesadores** y las Trusted Apps (Keymaster, Gatekeeper, biometría) corren en **TrustZone**. Se comunican con el kernel únicamente mediante **`/sys`, `/dev` e `ioctl`**. Al mantener exactamente las mismas rutas sysfs, nodos e ioctls de 5.4, One UI 8 y 9 funcionan sin fallos.

### 2. Módulos de Compatibilidad de One UI (`techpack/samsung/oneui/`)
Cargados en orden determinista durante `first_stage_init` (y omitidos automáticamente los `ONEUI_ONLY` en builds `aosp`):
- **`freecess.ko`** (congelador de procesos de One UI), **`sdp_dek.ko`** (Knox SDP para `vold`), **`sec_argos.ko`**, **`input_booster.ko`**, **`cpufreq_limit.ko`** (junto con ajuste de frecuencia cercana en `gpu_max_clock` para evitar `-ERANGE` en SSRM/HyPer), **`a52sxq_vrr_state.ko`** (120 Hz VRR), **`sec-battery.ko`** (`s2mu106` + `sm5451`), **`ufs_sec_sysfs.ko`**, **`blk_sec_stats.ko`**, **`exfat_aurora.ko` / `sdfat.ko`** y **`hid-samsung.ko`**.

### 3. Biometría Óptica y Puente con TrustZone 5.4
Cuatro capas trabajan en conjunto sin tocar el firmware de fábrica de la TZ:
1. **Puente TZ / TEE (`techpack/secure/`):** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`** (traduce asignaciones ION heredadas a heaps DMA-BUF de 6.12) + `qcom_scm a52_no_shm_bridge=1` (y bloqueo de `tz_log_dlkm` / `smmu_proxy_dlkm`).
2. **Sensor + Sysfs Samsung:** `fingerprint.ko` (Goodix GW9558X) + `fingerprint_sysfs.ko` (`/sys/class/fingerprint/*`).
3. **Pantalla HBM (`techpack/display/`):** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` sincronizan el modo HBM óptico en los 4 paneles AMOLED del A73.
4. **Cifrado UFS Inline (`ICE_RAW=1`):** `qcom_ice a52_no_hwkm=1` y `ufshcd_crypto_qti a52_raw_keys=1` mantienen el cifrado FBE `/data` con la TZ 5.4.

### 4. Quirks de Arranque Samsung, RIL y Memoria
- **`COMMAND_LINE_SIZE=4096`** + espejo de `/chosen/bootargs` a `/firmware/android` (`a52sxq_dsp_boot.ko`), **magic PROCA (`0xecefecef` en `Image+0x28`)**, ioctl QRTR **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`** (IMEI en primer arranque de One UI) y **Linux 6.12 Multi-zRAM + Writeback** (`zsmalloc.ko` + `zram.ko` nativos de GKI 6.12).

---

## 15. Créditos y Agradecimientos (Base `a52s` / `a52sxq` y SM7325)

- [**@kusti420**](https://github.com/kusti420) — Base del bring-up Linux 6.12 para SM7325 / Galaxy A52s 5G (`a52sxq`) y todos los componentes `a52*` / `a52sxq*`.
- [**@Simon1511**](https://github.com/Simon1511) — Kernel AOSP LineageOS `sm7325` / `a73xq` y adaptaciones de UDFPS/HBM.
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Referencia Nova-Kernel SM7325.
- [**@utkustnr**](https://github.com/utkustnr) — Referencia MCK.
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA.
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Port de Aurora Kernel para Galaxy A73 5G (`a73xq`), trabajo estricto de KMI GKI y mantenimiento.
