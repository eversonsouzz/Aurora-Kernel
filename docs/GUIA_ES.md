# Guía Definitiva: Cómo Traer, Entender y Compilar Linux 6.12 en Galaxy A73 5G (`a73xq` — Aurora Kernel)

Este documento reúne **todos los detalles técnicos** de cómo **Aurora Kernel (Linux 6.12.81)** fue portado y compilado para el **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — tanto para **One UI** como para **AOSP / LineageOS** (probado con éxito en **Axion Android 16**).

Está escrito para que **cualquier persona** pueda aprender, reproducir, modificar y depurar todo **de forma independiente y sin IA**.

---

## 1. ¿Cómo puede un teléfono de 2022 (Linux 5.4) ejecutar Linux 6.12?

El Galaxy A73 5G usa el SoC **Qualcomm Snapdragon 778G (`SM7325` / nombre en clave `yupik`)**, que salió de fábrica con **Linux 5.4**. Llevar un teléfono directamente de 5.4 a 6.12 desde cero suele ser casi imposible — lo que lo hace posible en SM7325 es su chip hermano:

- Qualcomm fabrica el chip industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, que comparte prácticamente el **mismo silicio** que el Snapdragon 778G (`SM7325`).
- Al ser un chip IoT con soporte extendido, Qualcomm (**CodeLinaro / CLO**) mantuvo sus drivers oficiales de SoC hasta **Linux 6.12**.
- Aurora Kernel combina **3 pilares**:
  1. **Núcleo GKI:** Google Android Common Kernel (**ACK `android16-6.12-2026-06_r3`**, Linux `6.12.81`).
  2. **Drivers del SoC (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + árboles `techpack/` de Qualcomm (GPU Adreno 642L, Display MSM DRM, Cámara Spectra, Audio Bolero/Q6, Video Venus, Wi-Fi/BT WCN6750, Módem DataIPA/RMNET y SecureMSM).
  3. **Hardware específico del Galaxy A73 5G (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (cargador/fuelgauge/MUIC/USB-PD/LEDs), pantalla táctil Synaptics S3908, los 4 paneles AMOLED del A73, huella óptica Goodix GW9558X, amplificadores estéreo Cirrus Logic CS35L41, NFC NXP PN547, vibrador y sensores ADSP.

> [!NOTE]
> **¿Por qué el repositorio no incluye 1,3 millones de commits de Linux?**
> El historial completo de Git de Linux + ACK 6.12 supera los **4 GB**, choca con los límites de push de GitHub y hace que clonar en Termux o CI sea muy lento. Por eso Aurora parte de **4 commits base limpios por capas** (`ACK 6.12.81` → `qcom-soc` → `techpack/*` de Qualcomm → drivers/DTS del A73 + `build.sh` + CI), y cada cambio posterior tiene historial normal por commit.

---

## 2. Hoja de Ruta Completa: Cómo Hacer el Bring-up de Linux 6.12 Desde Cero (7 Fases)

Si quieres aprender a **traer Linux 6.12 a un dispositivo Qualcomm/Samsung 5.4 desde el día uno**, sigue estas 7 fases reales de ingeniería:

### Fase 1 — Encontrar una base Linux 6.12 para el SoC
- Comprueba si tu SoC (o un chip IoT hermano) tiene soporte oficial 6.12 en Qualcomm CLO (para SM7325: **QCM6490 / `yupik-iot`**).
- Obtén **Google ACK `android16-6.12`**, el árbol **CLO `qcom-soc` 6.12** y su fragmento de configuración (`lahaina_perf.fragment`).

### Fase 2 — Parches mínimos en el núcleo ACK (¡mantener GKI limpio!)
En Aurora Kernel el núcleo ACK se deja casi intacto para conservar la compatibilidad GKI (por eso **KernelSU LKM** funciona directamente sin parches in-tree). Solo hacen falta 2 ajustes en el núcleo:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): subir `COMMAND_LINE_SIZE` a **`4096`** — el bootloader Samsung (ABL) añade ~3,2 KiB de argumentos; con el valor por defecto `2048` se truncan y el teléfono no arranca.
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): parche de compatibilidad exFAT para almacenamiento Android/Samsung.

### Fase 3 — Compilar GKI (`out/gki`) + Staging de `qcom-soc` (`out/lahaina`)
- Instala la toolchain exacta de ACK 6.12 (`AOSP Clang r547379`, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Compila `Image` + `Module.symvers` en `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`).
- Ejecuta el **staging de `qcom-soc`** (`ensure_soc_staging()` en `build.sh`): copia `drivers/`, `net/` y archivos de `techpack/qcom-soc/common_sources.bzl` a `out/soc-repo-staging`, superpone `techpack/qcom-soc/` y aplica **3 diffs de compatibilidad**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configura `out/lahaina` con `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, compila los módulos del SoC SM7325 y genera `yupik.dtb` con símbolos (`DTC_FLAGS=-@`).

### Fase 4 — Construir el Device Tree (DTB + DTBO) y puentes 5.4 → 6.12
- Extrae el DTB/DTBO stock del teléfono y separa los nodos de la placa por subsistema en `arch/arm64/boot/dts/samsung/a73xq/`.
- Valida siempre los overlays con `fdtoverlay` y `ufdt-host/check.sh` (simula la validación del ABL de Samsung **antes** de flashear).
- Aplica los parches de puente para el firmware de la era 5.4 (detallados en la Sección 5).

### Fase 5 — Primer Arranque (First-Stage Mount + Consola)
- **Regla de oro:** ¡nunca intentes encender cámara, audio y Wi-Fi el primer día!
- Coloca en el ramdisk de primera etapa (`vendor_boot`) solo lo mínimo para montar UFS (`/system`, `/vendor`, `/data`) y llegar a ADB: relojes (`clk_qcom`, `gcc_sc7280`), reguladores, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` y PON/watchdog.
- Si hace panic antes de ADB, extrae `/sys/fs/pstore` o `sec_log` desde TWRP.

### Fase 6 — Portar los drivers de placa (`techpack/`) un subsistema a la vez
Con el sistema arrancando y con acceso a `dmesg`/`logcat`, porta en este orden:
1. **Display + Touch** (imagen y respuesta táctil).
2. **Power / Batería / USB** (S2MU106 + SM5451 + `sec-battery` + puente extcon `a52sxq_usb_glue` → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Video (`msm-vidc` con `.mdt`) + Audio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Módem (`dataipa`, `datarmnet`, `dev_ril_bridge`)**.
5. **Cámara (Spectra 6.12) + Huella óptica (Goodix GW9558X) + NFC (PN547) + Sensores (ADSP)**.

> [!TIP]
> **Cambios de API más frecuentes de Linux 5.4 → 6.12 al portar drivers:**
> - `platform_driver.remove` y `i2c_driver.remove` ahora devuelven `void` (no `int`).
> - `i2c_driver.probe` recibe solo `(struct i2c_client *)` (sin `const struct i2c_device_id *`).
> - `class_create("nombre")` ya no recibe `THIS_MODULE`.
> - `strlcpy()` fue eliminada → sustituir por `strscpy()`.
> - `of_get_named_gpio` heredado → migrar a `gpiod` o helpers actualizados.
> - Zonas térmicas sin trips → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.

### Fase 7 — Adaptaciones por ROM + Script Único + CI
- Mantener las diferencias entre `oneui` y `aosp` al mínimo (¡solo 6 archivos!).
- Unificar todo en un `build.sh` reproducible y activar GitHub Actions (`.github/workflows/build.yml`) con caché por etapa.

---

## 3. Arquitectura GKI 2.0 y Mapa Completo de las 14 Etapas de `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (Image GKI + Module.symvers)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 etapas techpack/ out-of-tree (.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + ramdisk + TWRP ZIP)"]
```

### Archivos de configuración (por qué no hay un `a73xq_defconfig` monolítico)
| Archivo | Propósito |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Base GKI oficial de Google (sin tocar). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Ajustes GKI de Aurora (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, ZRAM LZ4 por defecto, `CONFIG_THERMAL_STATISTICS=y`). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Activa los módulos del SoC SM7325 (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) solo en `out/lahaina`. |

### Todas las etapas de [`build.sh`](../build.sh) en orden de dependencias
1. **`gki`** — Compila `Image` GKI 6.12 + módulos GKI (`out/gki`).
2. **`config`** — Combina `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` con `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, ejecuta `modules_prepare` y enlaza `Module.symvers`/`vmlinux`.
3. **`soc`** — Prepara `out/soc-repo-staging` (con los 3 parches) y compila los módulos `qcom-soc` SM7325.
4. **`dtbs`** — Compila `yupik.dtb` base (`DTC_FLAGS=-@`).
5. **`collect`** *(y `hydrate` para caché)* — Recolecta `Image`, `yupik.dtb`, módulos stripped y `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 paneles AMOLED A73) + `qfprom-sys` + `msm_kgsl` (Adreno 642L).
8. **`touch`** — `sec_core` + Synaptics S3908 + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`.
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (aplica [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) y [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) en espacio de kernel sin denegaciones SELinux).
11. **`power`** — Stack completo de energía del A73 (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106`, `sm5451-charger`, `a52sxq_usb_glue` (puente extcon a `dwc3-msm`), `usb_notify_layer`, `sec_thermistor` (con zonas `ap-therm`/`pa-therm`/`wf-therm`), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (cargador split `.mdt`).
14. **`fingerprint`** — Goodix GW9558X UDFPS óptico.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`.
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko`.
18. **`oneui`** — Módulos de compatibilidad One UI + `ntfs3.ko` nativo de Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Ejecuta `scripts/aurora/package-zip.sh`.

---

## 4. Inventario Completo de Device Trees del A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| Archivo | Qué configura |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Overlay principal fusionado en `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | DTBO final empaquetado en `dtbo.img` (emparejado por `qcom,board-id` del ABL). |
| `a73xq-power.dtsi` | PMICs S2MU106 + SM5451, tablas de batería, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` y pines ADC (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 variantes de firmware por `lcd_id`, `support_fod`, `support_vrr` (`support_dex_mode` solo en `oneui`). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | Los 4 paneles AMOLED del A73, relojes DSI y ajustes SDE/HBM. |
| `a73xq-audio.dtsi` | Amplificadores estéreo Cirrus Logic CS35L41 (`18-0040`, `18-0041`) + rutas Bolero/WCD938x. |
| `a73xq-camera.dtsi` | Los 6 sensores de cámara (108MP + OIS + PMIC S2MPB03). |
| `a73xq-fingerprint.dtsi` | Sensor óptico bajo pantalla Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) y Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC, motor háptico DC y ajustes Argos. |

---

## 5. Pipeline de Empaquetado en 6 Pasos ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel `Image`:** verifica `COMMAND_LINE_SIZE=4096` en `System.map`.
2. **DTB fusionado (`vendor_boot.dtb`):**
   - Fusiona `a73xq-bringup-overlay.dtbo` sobre `yupik.dtb`.
   - Ejecuta [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (elimina `protocol@80`/`81` de SCMI para ejecutar `qcom-pmu-lib`/`memlat` en modo AP; corrige offset L3 EPSS `0x0920` → `0x90`).
   - Ejecuta [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (`THERMAL_NO_LIMIT = 0xffffffff`).
   - Ejecuta `ipa-iova-fix.sh` (ajuste IOVA del IPA).
   - Inyecta `/chosen/bootargs` con **`android_arch_task_struct_size=512`** (imprescindible para que WALT no corrompa `task_struct`), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **DTBO (`dtbo.img`) + Validación ABL (`ufdt-host/check.sh`):**
   - Aplica padding al DTBO y ejecuta el mismo verificador `libufdt` del bootloader para detectar overlays rotos antes de flashear.
4. **Vendor cmdline (`vendor-cmdline.txt`):**
   - Define `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path`, `androidboot.aurora.flavor=oneui|aosp`, `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
5. **Ramdisk de primera etapa (`first-stage.py` + `a52boot`):**
   - Calcula el orden exacto de carga (`depmod` / `modules.load`).
   - En la rama **`aosp`**, incluye [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) en el ramdisk de `vendor_boot` (`ext4`/`f2fs`/`erofs`, sin AVB).
6. **ZIP TWRP directo (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Usa la herramienta Rust `a52boot` + `detzip.py` para generar el ZIP flasheable en `out-aurora/` + `SHA256SUMS`.

---

## 6. Diferencias Exactas entre `oneui` y `aosp` (¡Solo 6 Archivos!)

| Archivo | Cambio en la rama `aosp` (probada en **Axion Android 16**) |
| --- | --- |
| [`build.sh`](../build.sh) | Cambia el `FLAVOR` por defecto de `oneui` a `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Exponen el nodo sysfs `fod_pressed` + `sysfs_notify()` que lee el sensor UDFPS de LineageOS/AOSP. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Reinicia `vdd->finger_mask` y `finger_mask_bl_level` en `ss_panel_off_post()` para evitar que el brillo HBM se quede bloqueado. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Elimina `support_dex_mode;` para no registrar `sec_touchpad` (`INPUT_PROP_POINTER`) en AOSP, evitando el puntero de ratón en la pantalla de bloqueo tras el arranque (se conserva en `oneui` para DeX). |

### Mejoras adicionales compartidas en ambas ramas
- **`CONFIG_THERMAL_STATISTICS=y`** en `vendor/a73xq_gki.fragment` (estadísticas para Thermal HAL / `dumpsys thermalservice`).
- **Zonas térmicas estándar (`ap-therm`, `pa-therm`, `wf-therm`)** registradas directamente en [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (sin conflictos `pinctrl` en DTS y manteniendo intacto el sysfs de One UI).
- **VoIP `VOIP_MAX_Q_LEN`** en [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, asignación dinámica por llamada).
- **WALT `input_boost` en AOSP:** [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) pone `input_boost` en `0` porque One UI tiene su propio Touch Booster. En AOSP, probar/activar `input_boost_freq = "1152000 0 0 0 1228800 0 0 0"`, `input_boost_ms = 80` y `policy4/7/walt/boost = 0` elimina la ligera latencia ocasional al salir de reposo.
- **USB/MTP/ADB (`a52sxq_usb_glue`):** `dwc3-msm` crea `/sys/class/udc/a600000.dwc3` al conectar el cable (`EXTCON_USB=true`); ver `/sys/class/udc` vacío sin cable es comportamiento normal.
- **KernelSU (LKM):** funciona directamente porque `Image` es GKI 6.12.81 limpio.

---

## 7. Cómo Compilar Desde Cero (Local o GitHub Actions)

### Requisitos (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Toolchains necesarias:
- **AOSP Clang `clang-r547379`** + **`bindgen 0.69.5`**
- **Rust `1.82.0`** con target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Atajo más rápido: haz fork del repositorio y ejecuta [`.github/workflows/build.yml`](../.github/workflows/build.yml) en GitHub Actions — descarga todo automáticamente, usa caché por etapa y sube el ZIP a GitHub Artifacts + Gofile.)*

### Comandos locales
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/ruta/a/clang-r547379/bin
export BINDGEN=/ruta/a/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Build completo + TWRP zip (AOSP o One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Recompilación rápida de 1 etapa + reempaquetado (ej: power, touch, audio):
./build.sh power zip
```

---

## 8. Lista de Depuración en el Dispositivo (Termux + Root, Sin IA)

| Síntoma | Comando en Termux (`su`) | Qué revisar |
| --- | --- | --- |
| **Fallo de driver / error de arranque** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Busca `probe failed`, `-ENOENT` (firmware faltante) o `Call trace`. |
| **Puntero de ratón / táctil raro** | `su -c 'getevent -lp'` | Revisa si algún dispositivo anuncia `INPUT_PROP_POINTER` (como `sec_touchpad`) o `REL_X`/`BTN_MOUSE`. |
| **Batería / temperatura** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Comprueba temperaturas (`AP`, `PA`, `BAT`), `capacity` y `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Con cable conectado debe mostrar `a600000.dwc3` y `mtp,adb`. |
| **Latencia táctil ocasional en AOSP** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Prueba el boost táctil en vivo sin recompilar. |
| **Cámara / Sensores / Audio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Confirma 6 cámaras (`0..4, 54`), 33 sensores + UDFPS y `lahaina-yupikidp-snd-card`. |

---

## 9. Anatomía del Arranque en Galaxy A73 5G (ABL → Linux 6.12 → Android)

Entender **qué pasa en los primeros segundos tras pulsar Power** separa adivinar de hacer ingeniería de kernel de verdad:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Lee boot.img (Image + PROCA magic en 0x28)"]
    A --> C["Lee vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Lee dtbo.img (a73xq-realboot-dtbo.dtbo por board-id)"]
    B --> E["2. ABL aplica DTBO sobre DTB (libufdt) y concatena cmdlines"]
    C --> E
    D --> E
    E --> F["3. Salta a Linux 6.12 Image (GKI limpio)"]
    F --> G["4. First-Stage Init (carga módulos críticos del ramdisk + fstab.qcom)"]
    G --> H["5. Monta /system, /vendor, /data (UFS + ICE raw keys)"]
    H --> I["6. Second-Stage Init (carga techpack/*.ko + a52sxq_dsp_boot)"]
    I --> J["7. Android HALs, SurfaceFlinger, Zygote -> Pantalla de Inicio"]
```

### Los 5 "Secretos" sin los cuales un Samsung 5.4 NO arranca en Linux 6.12
Configurados en [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) y `modules.options` dentro del ramdisk:

| Ajuste | Ubicación | Por qué es obligatorio |
| --- | --- | --- |
| **PROCA Magic (`0xecefecef` en offset `0x28`)** | Cabecera binaria de `Image` (`PROCA_MAGIC=1`) | El ABL de Samsung valida estos 4 bytes en la cabecera ARM64; sin ellos puede rechazar el arranque. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | El TrustZone (TZ) de la era 5.4 no implementa el SHM Bridge moderno de 6.12; sin desactivarlo las llamadas seguras fallan o dan panic. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **¡Crítico para `/data`!** El firmware 5.4 usa claves raw en ICE (Inline Crypto Engine) en lugar de HWKM de 6.12. Sin esto `/data` no se descifra. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Retiene el probe de drivers de audio/ADSP (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) hasta que ADSP arranque, evitando condiciones de carrera. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Calibra el umbral de subida de frecuencia de la GPU Adreno 642L. |

### Cómo calcula `first-stage.py` el orden de carga del ramdisk
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) resuelve automáticamente qué `.ko` van dentro del ramdisk de `vendor_boot`:
1. Parte de la lista oficial de Qualcomm (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. Quita los módulos exclusivos de Snapdragon 888 (`SM8350_ONLY`: `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko`, etc.).
3. Añade USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`) y botones/GPIOs del PMIC (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`).
4. Recorre `modules.dep` recursivamente para escribir `modules.load` **cargando siempre cada dependencia antes del módulo que la necesita**.

---

## 10. Ejemplos Prácticos en C: Portando un Driver 5.4 → 6.12 a Mano

Patrones reales **antes (Linux 5.4)** y **después (Linux 6.12)** que encontrarás al portar drivers Samsung/Qualcomm:

### 1) `remove()` devolviendo `void`
```c
/* ANTES (Linux 5.4) */
static int mi_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* DESPUÉS (Linux 6.12) */
static void mi_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` sin el segundo parámetro
```c
/* ANTES (Linux 5.4) */
static int mi_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* DESPUÉS (Linux 6.12) */
static int mi_i2c_probe(struct i2c_client *client)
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

### 4) Registrar una zona térmica sin trips (ejemplo real de [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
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

### 5) Resolver `Unknown symbol` en módulos out-of-tree (`KBUILD_EXTRA_SYMBOLS`)
Cuando un módulo en `techpack/samsung/power/` llama a un símbolo exportado por `sec_core.ko` o `qcom-soc`, `modpost` necesita sus CRCs. Por eso [`build.sh`](../build.sh) pasa:
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Consejo:** si un módulo falla con `Unknown symbol foo (err -2)` en `dmesg`, revisa dos cosas: (1) que el módulo proveedor esté listado **antes** en `modules.load`, y (2) que `foo` se exporte con `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` del mismo `Module.symvers`.

---

## 11. Cómo Leer un Kernel Panic y Encontrar la Línea Exacta en C (Sin IA)

Cuando el kernel falla y en `dmesg` o `/sys/fs/pstore/console-ramoops-0` aparece:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Encuentra el **archivo `.c` y la línea exacta** usando el binario **sin strip** (con símbolos de depuración):
```bash
# Para un crash dentro del núcleo principal (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# Para un crash dentro de un módulo .ko (usa el .ko original, NO el stripped de out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### Códigos de error más comunes en `dmesg`:
- **`-ENOENT (-2)`:** archivo de firmware faltante (revisa `firmware_class.path` y `/vendor/firmware*`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** propiedad ausente en DTS o valor fuera de rango.
- **`-EBUSY (-16)`:** conflicto de recurso (ej. dos drivers pidiendo el mismo GPIO/pinctrl o UDC ocupado).
- **`-EPROBE_DEFER (-517)`:** el driver espera otro recurso (reloj, regulador, IIO, bus) — si nunca se resuelve, revisa `cat /sys/kernel/debug/devices_deferred`.

---

## 12. Mantenimiento Continuo: Cómo Evolucionar el Kernel

### Añadir una nueva opción de Kconfig con seguridad
1. Si es del núcleo GKI (ej. `CONFIG_THERMAL_STATISTICS=y`), añádela en [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. Si es módulo del SoC SM7325, añádela en [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. Prueba la fusión antes de compilar:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. En GitHub Actions, cualquier cambio en `arch/arm64/configs/` invalida automáticamente la caché `aurora-base` y reconstruye el GKI limpio.

### Mantener `oneui` y `aosp` sincronizadas sin dolor de cabeza
- Aplica los cambios generales en **`oneui`** en commits pequeños y claros.
- Llévalos a **`aosp`** con `git cherry-pick <hash>` (solo los 6 archivos de la Sección 6 deben diferir entre ramas).
- Para cambios solo de documentación (`README.md`, `docs/`), agrega `[skip ci]` en el título del commit para no gastar minutos de CI innecesarios.

¡Con este manual completo, cualquier persona puede entender, depurar y evolucionar Linux 6.12 en el Galaxy A73 5G con total autonomía!
