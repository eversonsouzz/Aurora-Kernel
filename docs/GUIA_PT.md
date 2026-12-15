# Guia Definitivo: Como Trazer, Entender e Construir o Linux 6.12 no Galaxy A73 5G (`a73xq` — Aurora Kernel)

Este documento reúne **todos os detalhes técnicos** de como o **Aurora Kernel (Linux 6.12.81)** foi construído e portado para o **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — tanto para **One UI** quanto para **AOSP / LineageOS** (testado no **Axion Android 16**).

O objetivo é que **qualquer pessoa** consiga entender, reproduzir, modificar e depurar tudo **sem precisar de IA**.

---

## 1. Como um celular de 2022 (Linux 5.4) consegue rodar Linux 6.12?

O Galaxy A73 5G usa o SoC **Qualcomm Snapdragon 778G (`SM7325` / codinome `yupik`)**, lançado com **Linux 5.4**. Atualizar um kernel Android de 5.4 para 6.12 do zero normalmente seria inviável — o que torna isso possível no SM7325 é o silício irmão:

- A Qualcomm vende o chip industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, que compartilha praticamente o **mesmo silício** do Snapdragon 778G (`SM7325`).
- Por ser um chip IoT de suporte estendido, a Qualcomm (**CodeLinaro / CLO**) manteve os drivers oficiais do SoC até o **Linux 6.12**.
- O Aurora Kernel combina **3 pilares**:
  1. **Núcleo GKI:** Google Android Common Kernel (**ACK `android16-6.12-2026-06_r3`**, Linux `6.12.81`).
  2. **Drivers do SoC (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + `techpack/` (Adreno 642L GPU, MSM DRM Display, Spectra Camera, Bolero/Q6 Audio, Venus Video, WCN6750 Wi-Fi/BT, DataIPA/RMNET Modem, SecureMSM).
  3. **Hardware específico do Galaxy A73 5G (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (carregador/fuelgauge/MUIC/USB-PD/LEDs), touch Synaptics S3908, todos os 4 painéis AMOLED do A73, digital óptica Goodix GW9558X, amplificadores estéreo Cirrus Logic CS35L41, NFC NXP PN547, vibrador e sensores ADSP.

> [!NOTE]
> **Por que o repositório não carrega 1,3 milhão de commits do Linux?**
> O histórico inteiro do Linux + ACK 6.12 passa de **4 GB** e estoura limites de push do GitHub além de deixar o clone muito lento no Termux/CI. Por isso o repo começa com **4 commits base limpos por camada** (`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → drivers/DTS do A73 + `build.sh` + CI), e todas as mudanças novas têm histórico normal por commit.

---

## 2. Roteiro Completo: Como Fazer o Bring-up do Linux 6.12 do Zero (7 Fases)

Se você quiser aprender a **trazer o Linux 6.12 para um aparelho do zero**, siga exatamente esta ordem real de engenharia:

### Fase 1 — Identificar a base do SoC em 6.12
- Verifique se existe um chip irmão/IoT suportado no Qualcomm CLO 6.12 (no SM7325: **QCM6490 / `yupik-iot`**).
- Pegue a base do **Google ACK `android16-6.12`**, a árvore **`qcom-soc` 6.12** e o fragmento vendor (`lahaina_perf.fragment`).

### Fase 2 — Patches mínimos no núcleo ACK (o menor número possível!)
No Aurora Kernel, quase todo o núcleo ACK fica **intocado** para preservar a compatibilidade GKI (inclusive permitindo **KernelSU LKM** funcionar nativamente sem patch in-tree!). Apenas 2 ajustes essenciais entram no núcleo:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): mudar `COMMAND_LINE_SIZE` para **`4096`** — o bootloader Samsung (ABL) anexa ~3,2 KiB de parâmetros de boot; com o padrão `2048`, a cmdline é cortada e o aparelho não boota.
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): ajuste de compatibilidade exFAT para armazenamento Android/Samsung.

### Fase 3 — Compilar o GKI (`out/gki`) + Staging do `qcom-soc` (`out/lahaina`)
- Instale a toolchain exata do ACK 6.12 (`AOSP Clang r547379`, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Compile `Image` + `Module.symvers` em `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`).
- Faça o **staging do `qcom-soc`** (`ensure_soc_staging()` no `build.sh`): copia `drivers/`, `net/` e fontes listadas em `techpack/qcom-soc/common_sources.bzl` para `out/soc-repo-staging`, sobrepõe `techpack/qcom-soc/` e aplica os **3 diffs de compatibilidade**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configure `out/lahaina` com `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, compile os módulos do SoC e gere `yupik.dtb` com símbolos (`DTC_FLAGS=-@`).

### Fase 4 — Montar o Device Tree do aparelho (DTB + DTBO) e pontes 5.4 → 6.12
- Extraia o DTB/DTBO stock do aparelho e divida por subsistema em `arch/arm64/boot/dts/samsung/a73xq/`.
- Valide sempre com `fdtoverlay` e `ufdt-host/check.sh` (simula a validação do bootloader Samsung **antes** de flashar).
- Aplique os fixups necessários porque os firmwares do A73 são da geração 5.4 (detalhados na Seção 5).

### Fase 5 — Primeiro Boot (First-Stage Mount + Console)
- **Regra nº 1 de bring-up:** nunca tente subir câmera, áudio e Wi-Fi no primeiro boot!
- Coloque no ramdisk de first-stage (`vendor_boot`) apenas o mínimo para montar UFS (`/system`, `/vendor`, `/data`) e chegar ao ADB: clocks (`clk_qcom`, `gcc_sc7280`), reguladores, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` e PON/watchdog.
- Se der panic antes do ADB, colete `/sys/fs/pstore` ou `sec_log` via TWRP.

### Fase 6 — Portar os drivers do aparelho (`techpack/`) um por vez
Com o sistema bootando e `dmesg`/`logcat` acessíveis, porte subsistema por subsistema nesta ordem:
1. **Display + Touch** (para ver imagem e interagir).
2. **Power / Bateria / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Vídeo (`msm-vidc` com `.mdt`) + Áudio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Modem (`dataipa`, `datarmnet`, `dev_ril_bridge`)**.
5. **Câmera (Spectra 6.12) + Digital (Goodix GW9558X) + NFC (PN547) + Sensores (ADSP)**.

> [!TIP]
> **Mudanças de API mais comuns ao portar drivers do Linux 5.4 para o 6.12:**
> - `platform_driver.remove` e `i2c_driver.remove` agora retornam `void` (antes era `int`).
> - `i2c_driver.probe` recebe apenas `(struct i2c_client *)` (sem `const struct i2c_device_id *`).
> - `class_create("nome")` não recebe mais `THIS_MODULE`.
> - `strlcpy()` foi removido → usar `strscpy()`.
> - `of_get_named_gpio` legado → migrar para `gpiod` ou helpers novos.
> - Zonas térmicas sem trips → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.

### Fase 7 — Adaptações por ROM + Script Único + CI
- Separar o mínimo necessário entre `oneui` e `aosp` (apenas 6 arquivos!).
- Consolidar tudo num `build.sh` único e configurar GitHub Actions (`.github/workflows/build.yml`) com cache por estágio.

---

## 3. Arquitetura GKI 2.0 e Mapa Completo das 14 Etapas do `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (Image GKI + Module.symvers)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 estágios techpack/ out-of-tree (.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + ramdisk + TWRP ZIP)"]
```

### Arquivos de configuração (por que não existe um `a73xq_defconfig` único)
| Arquivo | Função |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Base GKI oficial do Google (intocada). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Overrides GKI do Aurora (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, ZRAM padrão LZ4, `CONFIG_THERMAL_STATISTICS=y`). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Ativa os drivers do SoC SM7325 (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) apenas em `out/lahaina`. |

### Todas as etapas de [`build.sh`](../build.sh) na ordem de dependência
1. **`gki`** — Compila `Image` GKI 6.12 + módulos GKI (`out/gki`).
2. **`config`** — Mescla `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` com `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, roda `modules_prepare` e liga `Module.symvers`/`vmlinux` do GKI em `out/lahaina`.
3. **`soc`** — Faz staging (`out/soc-repo-staging` + 3 patches) e compila os módulos SM7325 (`qcom-soc`).
4. **`dtbs`** — Compila o DTB base `yupik.dtb` (`DTC_FLAGS=-@`).
5. **`collect`** *(e `hydrate` para cache)* — Junta `Image`, `yupik.dtb`, módulos stripped e `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 painéis AMOLED A73) + `qfprom-sys` + `msm_kgsl` (Adreno 642L).
8. **`touch`** — `sec_core` + Synaptics S3908 + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`.
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (aplica [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) e [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) direto no kernel sem denials de SELinux).
11. **`power`** — Stack completo do A73 (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, charger, pmeter, fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (ponte extcon para `dwc3-msm`), `usb_notify_layer`, `sec_thermistor` (sysfs Samsung + zonas `ap-therm`/`pa-therm`/`wf-therm`), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (carregador split `.mdt`).
14. **`fingerprint`** — Goodix GW9558X optical UDFPS.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`.
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko`.
18. **`oneui`** — Módulos de compatibilidade One UI + `ntfs3.ko` nativo do Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Chama `scripts/aurora/package-zip.sh`.

---

## 4. Inventário Completo dos Device Trees do A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| Arquivo | O que configura |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Overlay principal mesclado diretamente no `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | DTBO final empacotado em `dtbo.img` (casado pelo `qcom,board-id` do ABL). |
| `a73xq-power.dtsi` | PMICs S2MU106 + SM5451, tabelas de bateria, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` e pinos ADC (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 variantes de firmware por `lcd_id`, `support_fod`, `support_vrr` (e `support_dex_mode` só na `oneui`). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | Todos os 4 painéis AMOLED do A73, clocks DSI e parâmetros SDE/HBM. |
| `a73xq-audio.dtsi` | Amplificadores estéreo Cirrus Logic CS35L41 (`18-0040`, `18-0041`) + rotas Bolero/WCD938x. |
| `a73xq-camera.dtsi` | 6 sensores de câmera (incluindo 108MP + OIS + PMIC S2MPB03). |
| `a73xq-fingerprint.dtsi` | Sensor óptico Goodix GW9558X sob a tela. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) e Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC, motor háptico DC, rede Argos. |

---

## 5. Pipeline de Empacotamento em 6 Etapas ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel `Image`:** valida `COMMAND_LINE_SIZE=4096` no `System.map`.
2. **DTB mesclado (`vendor_boot.dtb`):**
   - Aplica `a73xq-bringup-overlay.dtbo` em cima do `yupik.dtb`.
   - Roda [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (remove `protocol@80`/`81` do SCMI para destravar `qcom-pmu-lib`/`memlat` em modo AP; corrige offset L3 EPSS `0x0920` → `0x90`).
   - Roda [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (converte limites para `THERMAL_NO_LIMIT = 0xffffffff`).
   - Roda `ipa-iova-fix.sh` (ajuste de IOVA do IPA).
   - Injeta `/chosen/bootargs` com **`android_arch_task_struct_size=512`** (obrigatório para o WALT não corromper `task_struct` e dar bootloop), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **DTBO (`dtbo.img`) + Validação ABL (`ufdt-host/check.sh`):**
   - Gera o DTBO com padding e executa o mesmo verificador `libufdt` usado pelo bootloader Qualcomm/Samsung para garantir que nenhum overlay quebrado chegue ao celular.
4. **Vendor cmdline (`vendor-cmdline.txt`):**
   - Define `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
5. **Ramdisk de first-stage (`first-stage.py` + `a52boot`):**
   - Resolve a ordem exata de dependências (`depmod` / `modules.load`) dos módulos de first-stage e second-stage.
   - Na branch **`aosp`**, embute [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) no ramdisk do `vendor_boot` (`ext4`/`f2fs`/`erofs`, sem AVB).
6. **ZIP TWRP direto (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Usa o utilitário Rust `a52boot` + `detzip.py` para gerar o ZIP flashável determinístico em `out-aurora/` + `SHA256SUMS`.

---

## 6. Diferenças Exatas entre `oneui` e `aosp` (Apenas 6 Arquivos!)

| Arquivo | O que muda na branch `aosp` (testada no **Axion Android 16**) |
| --- | --- |
| [`build.sh`](../build.sh) | `FLAVOR` padrão alterado de `oneui` para `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Expõem o sysfs `fod_pressed` + `sysfs_notify()` que o sensor UDFPS da LineageOS/AOSP lê ao encostar o dedo na digital. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Zera `vdd->finger_mask` e `finger_mask_bl_level` em `ss_panel_off_post()` para evitar brilho preso em HBM ao desligar a tela. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Remove `support_dex_mode;` para não registrar `sec_touchpad` (`INPUT_PROP_POINTER`), eliminando o ponteiro do mouse na tela de bloqueio no boot (preservado na `oneui` para o DeX). |

### Pontos extras já aplicados nas duas branches
- **`CONFIG_THERMAL_STATISTICS=y`** em `vendor/a73xq_gki.fragment` (estatísticas para Thermal HAL / `dumpsys thermalservice`).
- **Zonas térmicas `ap-therm`, `pa-therm` e `wf-therm`** registradas dentro de [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (evita conflito de `pinctrl` no DTS e mantém sysfs One UI intacto).
- **VoIP `VOIP_MAX_Q_LEN`** em [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, alocação dinâmica por chamada).
- **WALT `input_boost` no AOSP:** em [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf), o `input_boost` fica `0` (porque a One UI tem Touch Booster próprio). No AOSP, testar/habilitar `input_boost_freq = "1152000 0 0 0 1228800 0 0 0"`, `input_boost_ms = 80` e `policy4/7/walt/boost = 0` elimina micro-atrasos no toque ao sair de idle.
- **USB/MTP/ADB (`a52sxq_usb_glue`):** o `dwc3-msm` só cria `/sys/class/udc/a600000.dwc3` quando o cabo é plugado (`EXTCON_USB=true`); com o cabo desconectado, `/sys/class/udc` ficar vazio é comportamento esperado.
- **KernelSU (LKM):** funciona direto porque o `Image` é GKI 6.12.81 limpo.

---

## 7. Como Compilar do Zero (Local ou GitHub Actions)

### Pré-requisitos (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Toolchains necessárias:
- **AOSP Clang `clang-r547379`** + **`bindgen 0.69.5`**
- **Rust `1.82.0`** com target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Atalho mais fácil: faça fork do repo e rode [`.github/workflows/build.yml`](../.github/workflows/build.yml) no GitHub Actions — ele baixa tudo sozinho, usa cache por estágio e sobe o ZIP pronto no GitHub Artifacts + Gofile.)*

### Comandos locais
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/caminho/para/clang-r547379/bin
export BINDGEN=/caminho/para/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Build completo + ZIP TWRP (AOSP ou One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Recompilar só 1 estágio + reempacotar ZIP (ex: power, touch, audio):
./build.sh power zip
```

---

## 8. Checklist Real de Depuração no Celular (Termux + Root, Sem IA)

| Sintoma | Comando no Termux (`su`) | O que verificar |
| --- | --- | --- |
| **Driver falhou / erro no boot** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Procure `probe failed`, `-ENOENT` (firmware faltando) ou `Call trace`. |
| **Ponteiro do mouse / touch estranho** | `su -c 'getevent -lp'` | Procure dispositivos com `INPUT_PROP_POINTER` (ex: `sec_touchpad`) ou `REL_X`/`BTN_MOUSE`. |
| **Bateria / thermal** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Verifique temperaturas (`AP`, `PA`, `BAT`), `capacity` e `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Com cabo plugado deve mostrar `a600000.dwc3` e `mtp,adb`. |
| **Touch meio lento no AOSP** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Testa boost de toque ao vivo sem recompilar. |
| **Câmera / Sensores / Áudio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Confirme 6 câmeras (`0..4, 54`), 33 sensores + UDFPS e `lahaina-yupikidp-snd-card`. |

Com esse mapa completo (**Base QCM6490/ACK → Patches de núcleo → 14 estágios `build.sh` → DTS + fixups 5.4→6.12 → One UI vs AOSP → Diagnóstico no aparelho**), qualquer pessoa consegue aprender e manter o Linux 6.12 no A73 com total independência!
