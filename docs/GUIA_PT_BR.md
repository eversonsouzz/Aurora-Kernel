# Guia Definitivo: Como Trazer, Entender e Construir o Linux 6.12 no Galaxy A73 5G (`a73xq` — Aurora Kernel)

Este documento reúne **todos os detalhes técnicos** de como o **Aurora Kernel v2.1 (Linux 6.12.97)** foi construído, endurecido para compatibilidade estrita com GKI KMI e portado para o **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — tanto para **One UI (One UI 8 e 9)** quanto para **AOSP / LineageOS** (verificado no **Axion Android 16** e no **LineageOS 24 / Android 17**).

O objetivo é que **qualquer pessoa** consiga entender, reproduzir, modificar e depurar tudo **passo a passo e de forma independente**.

---

## 1. Como um celular de 2022 (Linux 5.4) consegue rodar Linux 6.12?

O Galaxy A73 5G usa o SoC **Qualcomm Snapdragon 778G (`SM7325` / codinome `yupik`)**, lançado com **Linux 5.4**. Atualizar um kernel Android de 5.4 para 6.12 do zero normalmente seria inviável — o que torna isso possível no SM7325 é o silício irmão:

- A Qualcomm vende o chip industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, que compartilha praticamente o **mesmo silício** do Snapdragon 778G (`SM7325`).
- Por ser um chip IoT de suporte estendido, a Qualcomm (**CodeLinaro / CLO**) manteve os drivers oficiais do SoC até o **Linux 6.12**.
- O Aurora Kernel combina **3 pilares**:
  1. **Núcleo GKI:** Google Android Common Kernel (**ACK `android16-6.12-2026-12_r7`**, Linux `6.12.97`, KMI 7), alinhado à KMI estrita do `android16-6.12` (`gki/aarch64/abi.stg`).
  2. **Drivers do SoC (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + árvores `techpack/` da Qualcomm (GPU Adreno 642L, Display MSM DRM, Câmera Spectra, Áudio Bolero/Q6, Vídeo Venus, Wi-Fi/BT WCN6750, Modem DataIPA/RMNET e SecureMSM).
  3. **Hardware específico do Galaxy A73 5G (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (carregador/fuelgauge/MUIC/USB-PD/LEDs), touch Synaptics S3908 (com modo de rejeição de ruído do carregador via VBUS), todos os 4 painéis AMOLED do A73, digital óptica Goodix GW9558X, amplificadores estéreo Cirrus Logic CS35L41, NFC NXP PN547, vibrador, sensores ADSP e `exfat_aurora.ko`.

> [!NOTE]
> **Por que o repositório não carrega 1,3 milhão de commits do Linux?**
> O histórico inteiro do Linux + ACK 6.12 passa de **4 GB**, estoura limites de push do GitHub e deixa o clone muito lento no Termux e no CI. Por isso o Aurora começa com **4 commits base limpos por camada** (`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → drivers/DTS do A73 + `build.sh` + CI), e todas as mudanças novas têm histórico normal por commit.

---

## 2. Roteiro Completo: Como Fazer o Bring-up do Linux 6.12 do Zero (7 Fases)

Se você quiser aprender a **trazer o Linux 6.12 para um aparelho Qualcomm/Samsung 5.4 do zero**, siga exatamente estas 7 fases reais de engenharia:

### Fase 1 — Identificar a base do SoC em 6.12
- Verifique se existe um chip irmão/IoT suportado oficialmente no Qualcomm CLO 6.12 (no SM7325: **QCM6490 / `yupik-iot`**).
- Pegue a base do **Google ACK `android16-6.12`**, a árvore **CLO `qcom-soc` 6.12** e o fragmento vendor (`lahaina_perf.fragment`).

### Fase 2 — Patches mínimos no núcleo ACK (mantenha o GKI limpo!)
No Aurora Kernel, quase todo o núcleo ACK fica **intocado** para preservar a compatibilidade estrita com o GKI `android16-6.12` (é por isso que **KernelSU LKM** e imagens GKI `AnyKernel3` de terceiros funcionam nativamente sem patch in-tree!). Apenas 2 ajustes entram no `Image` próprio do Aurora:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): mudar `COMMAND_LINE_SIZE` para **`4096`** — o bootloader Samsung (ABL) anexa ~3,2 KiB de parâmetros de boot; com o padrão `2048`, a cmdline é cortada. *(Para imagens GKI de terceiros com 2048 bytes, o `a52sxq_dsp_boot.ko` também espelha `/chosen/bootargs` intacto para `/firmware/android` — veja a Seção 13.)*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): otimização de readahead de diretórios + `blk_start_plug` no exFAT para listagem rápida de pastas no cartão SD em armazenamento Android/Samsung. *(Para imagens GKI de terceiros sem esse patch, o Aurora também embarca o módulo out-of-tree limpo na KMI **`exfat_aurora.ko`** — veja a Seção 13.)*

### Fase 3 — Compilar o GKI (`out/gki`) + Staging do `qcom-soc` (`out/lahaina`)
- Instale a toolchain exata do `android16-6.12` (**`AOSP Clang r536225`**, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Compile `Image` + `Module.symvers` em `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`) com **`KBUILD_GENDWARFKSYMS_STABLE=1`** e **`-D__ANDROID_COMMON_KERNEL__`**, desabilitando `CONFIG_RUST_INLINE_HELPERS` (evita erro de compilação entre bitcode LLVM 19.1.1 do rustc e LLVM 19.0.1 do clang que causava kernel panic em `__ashmem_init`).
- Rode o **staging do `qcom-soc`** (`ensure_soc_staging()` no `build.sh`): copia `drivers/`, `net/` e os arquivos de `techpack/qcom-soc/common_sources.bzl` para `out/soc-repo-staging`, sobrepõe `techpack/qcom-soc/` e aplica **3 diffs de compatibilidade**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configure `out/lahaina` com `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, compile os módulos do SoC SM7325 e gere `yupik.dtb` com símbolos (`DTC_FLAGS=-@`).

### Fase 4 — Montar Device Tree (DTB + DTBO) e Pontes de Firmware 5.4 → 6.12
- Extraia o DTB/DTBO stock do aparelho e organize os nós da placa por subsistema em `arch/arm64/boot/dts/samsung/a73xq/`.
- Sempre valide os overlays com `fdtoverlay` e `ufdt-host/check.sh` (simula a validação do ABL da Samsung **antes** de flashear).
- Aplique os fixups de ponte para firmware 5.4 (detalhados nas Seções 5 e 9).

### Fase 5 — Primeiro Boot (First-Stage Mount + Console)
- **Regra de ouro do bring-up:** nunca tente subir câmera, áudio e Wi-Fi no primeiro dia!
- Coloque no ramdisk de primeiro estágio (`vendor_boot`) apenas os módulos mínimos para montar UFS (`/system`, `/vendor`, `/data`) e chegar ao ADB: clocks (`clk_qcom`, `gcc_sc7280`), reguladores, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` e PON/watchdog.
- Se der panic antes do ADB, puxe `/sys/fs/pstore` ou `sec_log` pelo TWRP.

### Fase 6 — Portar Drivers da Placa (`techpack/`) Um Subsistema por Vez
Assim que o celular bootar e você tiver `dmesg` + `logcat`, traga os subsistemas nesta ordem:
1. **Display + Touch** (vídeo na tela + interação + rejeição de ruído de carregador via VBUS).
2. **Energia / Bateria / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Vídeo (`msm-vidc` com `.mdt`) + Áudio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Modem (`dataipa`, `datarmnet`, `dev_ril_bridge`, ioctl QRTR SSR)**.
5. **Câmera (Spectra 6.12) + Digital Óptica (Goodix GW9558X) + NFC (PN547) + Sensores (ADSP)**.

> [!TIP]
> **Mudanças de API mais comuns do Linux 5.4 → 6.12 ao portar drivers:**
> - `platform_driver.remove` e `i2c_driver.remove` agora retornam `void` (e não `int`).
> - `i2c_driver.probe` recebe apenas `(struct i2c_client *)` (sem `const struct i2c_device_id *`).
> - `class_create("nome")` não recebe mais `THIS_MODULE`.
> - `strlcpy()` foi removida → troque por `strscpy()`.
> - `of_get_named_gpio` legado → migre para `gpiod` ou helpers atualizados.
> - Zonas térmicas sem trips → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.
> - Módulos GKI KMI estritos devem evitar `__symbol_get()`/`__symbol_put()` e importar `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` quando necessário (veja a Seção 13).

### Fase 7 — Adaptações de ROM, Auditoria KMI Estrita, Script Único e CI
- Mantenha as diferenças entre One UI e AOSP mínimas e cirúrgicas (apenas 11 arquivos entre as duas branches!).
- Audite automaticamente cada `.ko` empacotado contra `gki/aarch64/abi.stg` via `scripts/aurora/check-kmi-modules.py`.
- Empacote todas as etapas num único `build.sh` reproduzível e configure o GitHub Actions (`.github/workflows/build.yml`) com cache por etapa e publicação automática no **GitHub Releases**, **GitHub Actions Artifacts** e **Gofile**.

---

## 3. Arquitetura GKI 2.0 e Mapa Completo das 14 Etapas do `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 etapas de módulos techpack/ out-of-tree (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + check-kmi-modules.py + ramdisk + ZIP TWRP)"]
```

### Arquivos de configuração (por que não existe um único `a73xq_defconfig` monolítico)
| Arquivo | Finalidade |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Base oficial Google GKI (mantida intacta). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Overrides GKI do Aurora (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, ZRAM padrão LZ4, `CONFIG_THERMAL_STATISTICS=y`, `# CONFIG_RUST_INLINE_HELPERS is not set` para evitar o panic em `__ashmem_init` entre LLVM 19.1.1/19.0.1). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Habilita os módulos do SoC SM7325 (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) apenas em `out/lahaina`. |

### Todas as etapas do [`build.sh`](../build.sh) em ordem de dependência
1. **`gki`** — Compila o `Image` GKI Linux 6.12 + módulos GKI (`out/gki`) com `clang-r536225`, `KBUILD_GENDWARFKSYMS_STABLE=1` e `-D__ANDROID_COMMON_KERNEL__`, alinhando os CRCs à KMI oficial `android16-6.12` (`scripts/aurora/check-kmi.py`).
2. **`config`** — Mescla `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` com `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, roda `modules_prepare` e linka `Module.symvers`/`vmlinux` de `out/gki` para `out/lahaina`.
3. **`soc`** — Prepara `out/soc-repo-staging` (com os 3 patches) e compila os módulos `qcom-soc` do SM7325 (incluindo `af_qrtr.c` com o ioctl Samsung `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` para SSR do modem).
4. **`dtbs`** — Compila o `yupik.dtb` base (`DTC_FLAGS=-@`).
5. **`collect`** *(e `hydrate` para CI com cache)* — Coleta `Image`, `yupik.dtb`, módulos stripados e `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 painéis AMOLED do A73, exporta `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L, acesso devfreq limpo na KMI via `kernfs_find_and_get`).
8. **`touch`** — `sec_core` (com `SEC_INPUT_VBUS=1` e `sec_input_vbus_bind_ops()`) + Synaptics S3908 (modo de rejeição de ruído de carregador) + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + `wlan-platform` WCN6750 + `wlan.ko` (com fallback regulatório de 5 GHz para códigos de país sem suporte, ex.: `SY` → `AE`, e concorrência desbloqueada de Wi-Fi 5 GHz + Hotspot Móvel).
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (aplica [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) e [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) nativamente no kernel sem negações SELinux, e espelha `/chosen/bootargs` `androidboot.*` em `/firmware/android` no `first_stage_init`).
11. **`power`** — Pilha de energia completa do A73 (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, carregador, pmeter, fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (ponte extcon para `dwc3-msm`), `usb_notify_layer` (registra ops do notificador VBUS em `sec_common_fn`), `sec_thermistor` (sysfs Samsung + zonas térmicas `ap-therm`/`pa-therm`/`wf-therm`), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (carregador de firmware dividido `.mdt`).
14. **`fingerprint`** — Sensor óptico sob a tela Goodix GW9558X.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (envia notificador DRB para `msm_drm`).
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko` (wrapper VFS limpo na KMI + vínculo direto com `sec_vibrator`).
18. **`oneui`** — Módulos de compatibilidade One UI + **`exfat_aurora.ko`** (driver exFAT out-of-tree limpo na KMI com readahead de diretórios + `blk_start_plug`) + `ntfs3.ko` nativo do Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Roda `scripts/aurora/package-zip.sh` (incluindo auditoria estrita de KMI via `scripts/aurora/check-kmi-modules.py`).

---

## 4. Inventário Completo dos Device Trees do A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| Arquivo | O que ele configura |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Overlay principal da placa mesclado no `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | DTBO final empacotado em `dtbo.img` (casado pelo ABL via `qcom,board-id`). |
| `a73xq-power.dtsi` | PMICs S2MU106 + SM5451, tabelas de bateria, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` e pinos ADC (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 firmwares por `lcd_id`, `support_fod`, `support_vrr`, `support_vbus_notifier` (`support_dex_mode` somente na `oneui`). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | Todos os 4 painéis AMOLED do A73, clocks DSI e ajustes de SDE/HBM. |
| `a73xq-audio.dtsi` | Amplificadores estéreo Cirrus Logic CS35L41 (`18-0040`, `18-0041`) + roteamento Bolero/WCD938x. |
| `a73xq-camera.dtsi` | Todos os 6 sensores de câmera (108MP + OIS + PMIC S2MPB03). |
| `a73xq-fingerprint.dtsi` | Sensor óptico sob a tela Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) e Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA e FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NFC NXP PN547, motor háptico DC e ajustes de rede Argos. |

---

## 5. Pipeline de Empacotamento em 6 Etapas ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel `Image`:** valida `COMMAND_LINE_SIZE=4096` no `System.map`.
2. **DTB mesclado do A73 (`vendor_boot.dtb`):**
   - Mescla `a73xq-bringup-overlay.dtbo` em `yupik.dtb`.
   - Roda [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (remove SCMI `protocol@80`/`81` para `qcom-pmu-lib`/`memlat` rodarem em modo AP; corrige offset L3 EPSS `0x0920` → `0x90`).
   - Roda [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (define `THERMAL_NO_LIMIT = 0xffffffff`).
   - Roda `ipa-iova-fix.sh` (ajuste de IOVA do IPA).
   - Injeta em `/chosen/bootargs`: **`android_arch_task_struct_size=512`** (obrigatório para o WALT não corromper `task_struct` e dar bootloop), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **DTBO com padding (`dtbo.img`) + Validação ABL (`ufdt-host/check.sh`):**
   - Aplica padding no DTBO e executa o mesmo verificador `libufdt` usado pelo ABL da Samsung/Qualcomm para detectar overlays quebrados antes do flash.
4. **Cmdline vendor (`vendor-cmdline.txt`) e Ramdisk Base Limpo:**
   - O `vendor_boot-base.img` teve **94 módulos mortos legados do 5.4.302 removidos** (reduzindo de 8,00 MB para 1004 KB enquanto preserva `header_version=3`, `first_stage_ramdisk/fstab.qcom` e todos os 4 firmwares do touch Synaptics S3908).
   - Define `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `androidboot.a52sxq.k612vb=1` (exigido pelo `netbpfload.rc` da One UI para usar o `netbpfload` do Tethering APEX em vez do `netbpfload_a52b` do 5.4, evitando `netd1shot-fail`), `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
   - Na branch **`aosp`**, também passa **`androidboot.verifiedbootstate=orange`** para o `init` reconhecer o aparelho desbloqueado (sobrescrevendo o `androidboot.verifiedbootstate=` vazio do ABL da Samsung) e carregar `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`), corrigindo `netd1shot-fail` no LineageOS 24 / Android 17.
5. **Ramdisk de módulos de 1º estágio (`first-stage.py` + `a52boot`) + Auditoria KMI Estrita (`check-kmi-modules.py`):**
   - Resolve a ordem exata de `depmod`/`modules.load` para 1º e 2º estágios (carregando `exfat_aurora.ko` antes de `sdfat.ko`, e `sec_vibrator.ko` + `dc_vibrator.ko` antes de `adsp_factory_dlkm.ko`).
   - Executa [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) em **cada `.ko` empacotado** contra [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) (símbolos + CRCs na ordem exata de `modules.load`) — falhando o build na hora se qualquer símbolo fora da KMI entrar.
   - Na branch **`aosp`**, empacota [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) dentro do ramdisk de `vendor_boot` (`ext4`/`f2fs`/`erofs`, sem AVB).
6. **ZIP TWRP Direto (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Usa a ferramenta Rust `a52boot` + `detzip.py` para gerar um ZIP TWRP determinístico e flasheável em `out-aurora/` + `SHA256SUMS`.

---

## 6. Diferenças Exatas entre `oneui` e `aosp` (Apenas 11 Arquivos!)

| Arquivo | O que muda na branch `aosp` (verificado no **Axion Android 16** e **LineageOS 24**) |
| --- | --- |
| [`build.sh`](../build.sh) | Muda o `FLAVOR` padrão de `oneui` para `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Expõem o sysfs `fod_pressed` + `sysfs_notify()` esperado pelo sensor UDFPS do LineageOS/AOSP. |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | Emite `KEY_BLACK_UI_GESTURE` (`0x1c7`) **apenas** para `SPONGE_EVENT_TYPE_SINGLE_TAP`, eliminando vibrações hápticas indesejadas ao tocar na área da digital com o aparelho desbloqueado no AOSP/Axion. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Zera `vdd->finger_mask` e `finger_mask_bl_level` em `ss_panel_off_post()` para o HBM nunca travar ao desligar a tela. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Remove `support_dex_mode;` para não registrar `sec_touchpad` (`INPUT_PROP_POINTER`) no AOSP, eliminando o ponteiro de mouse na tela de bloqueio (mantido na `oneui` para o DeX). |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | Habilita `input_boost` WALT de 80 ms (`1152000` silver / `1228800` gold) e `walt/boost = 0` neutro em `policy4`/`policy7` no AOSP (a One UI usa o Touch Booster da Samsung). |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | Empacota [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) e passa `androidboot.verifiedbootstate=orange` para carregar `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`), corrigindo `netd1shot-fail` no LineageOS 24. |

### Melhorias compartilhadas em ambas as branches (`oneui` e `aosp`)
- **KMI GKI `android16-6.12` estrita unificada:** todos os módulos vendor passam no `check-kmi-modules.py` contra `gki/aarch64/abi.stg`, permitindo usar imagens GKI `AnyKernel3` de terceiros (Google GKI, WildKernels, KernelSU-Next, SUSFS) diretamente — veja a Seção 13 para todos os detalhes.
- **`exfat_aurora.ko`:** driver exFAT out-of-tree limpo na KMI com readahead de diretórios + `blk_start_plug`, substituindo o `exfat` embutido sem patch do GKI no `first_stage_init` para manter a navegação em cartões SD rápida na One UI e no AOSP mesmo com imagens GKI de terceiros.
- **Espelhamento `/chosen/bootargs` → `/firmware/android` (`a52sxq_dsp_boot.ko`):** recupera `ro.boot.em.model`, `ro.boot.rp`, `ro.boot.bootloader` e a seleção de firmware Wi-Fi WPSS quando imagens GKI de terceiros cortam `/proc/cmdline` em `COMMAND_LINE_SIZE=2048`.
- **Ioctl QRTR de SSR do modem ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)):** implementa o `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) da Samsung usando `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` exportado na KMI sobre `qcom,yupik-modem-pas`, corrigindo `RADIO_UNAVAILABLE` (sem IMEI/baseband) no primeiro boot da One UI após Format Data / pré-configuração de CSC.
- **Fallback de código de país para Wi-Fi 5 GHz (`qcacld-3.0`):** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) e [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) redirecionam códigos de país não suportados (como `SY`) para `AE`, mantendo o Wi-Fi de 5 GHz ativo.
- **Concorrência Wi-Fi 5 GHz + Hotspot Móvel (`qcacld-3.0`):** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) ignora o `skip_6g_and_indoor_freq_scan=1` do `WCNSS_qcom_cfg.ini` de fábrica (`skip_6g_and_indoor_freq = false`) e [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) preserva o `dwell_time_passive` concorrente (110 ms) no WCN6750 não-DBS, mantendo redes Wi-Fi 5 GHz indoor/DFS visíveis, conectáveis e utilizáveis em velocidade máxima com o Hotspot (SoftAP) ligado.
- **Rejeição de ruído de carregador VBUS no Synaptics S3908:** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` conecta `DC_ENABLE_CHARGER_CONNECTED` via `sec_input_vbus_bind_ops()`, corrigindo toques fantasma carregando (`nlvl=255`).
- **`CONFIG_THERMAL_STATISTICS=y`** em `vendor/a73xq_gki.fragment` (estatísticas para Thermal HAL / `dumpsys thermalservice`).
- **Zonas térmicas padrão (`ap-therm`, `pa-therm`, `wf-therm`)** registradas direto no [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (zero conflito de pinctrl no DTS, sysfs da One UI intacto).
- **VoIP `VOIP_MAX_Q_LEN`** em [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, alocação dinâmica por chamada).
- **USB/MTP/ADB (`a52sxq_usb_glue`):** o `dwc3-msm` cria `/sys/class/udc/a600000.dwc3` dinamicamente ao conectar o cabo (`EXTCON_USB=true`); `/sys/class/udc` vazio fora do cabo é comportamento esperado.
- **KernelSU (LKM):** funciona de fábrica porque o `Image` é GKI 6.12.97 limpo.

---

## 7. Como Compilar do Zero (Local ou GitHub Actions)

### Pré-requisitos no Host (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Toolchains obrigatórias:
- **AOSP Clang `clang-r536225`** *(toolchain oficial `android16-6.12` correspondente a `build.config.constants`)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`** com target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Atalho mais fácil: faça fork do repositório e rode [`.github/workflows/build.yml`](../.github/workflows/build.yml) no GitHub Actions — ele baixa todas as toolchains automaticamente, faz cache de cada etapa, executa a auditoria KMI estrita e publica o ZIP TWRP flasheável no **GitHub Releases**, **GitHub Actions Artifacts** e **Gofile**.)*

### Comandos para Compilação Local
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/caminho/para/clang-r536225/bin
export BINDGEN=/caminho/para/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Build completo + ZIP TWRP (AOSP ou One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Rebuild incremental rápido de uma etapa + reempacotar ZIP (ex.: power, touch, audio):
./build.sh power zip
```

---

## 8. Checklist Real de Depuração no Celular (Termux + Root)

| Sintoma | Comando no Termux (`su`) | O que verificar |
| --- | --- | --- |
| **Driver falhou / problema de boot** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Procure por `probe failed`, `-ENOENT` (firmware faltando), `Unknown symbol` ou `Call trace`. |
| **Ponteiro de mouse / touch estranho** | `su -c 'getevent -lp'` | Procure dispositivos com `INPUT_PROP_POINTER` (ex.: `sec_touchpad`) ou `REL_X`/`BTN_MOUSE`. |
| **Bateria / temperatura** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Verifique temperaturas (`AP`, `PA`, `BAT`), `capacity` e `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Com cabo conectado, deve mostrar `a600000.dwc3` e `mtp,adb`. |
| **Bootargs / exFAT em GKI de terceiros** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | Confirme que `exfat_aurora` está carregado e que `/firmware/android` espelha `em.model`, `rp` e `bootloader`. |
| **Ajuste de touch boost WALT** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Testa o touch boost ao vivo sem recompilar. |
| **Câmera / Sensores / Áudio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Confirme 6 câmeras (`0..4, 54`), 33 sensores + UDFPS e `lahaina-yupikidp-snd-card`. |

Com esse mapa completo (**base QCM6490/ACK → patches mínimos no núcleo → 14 etapas do `build.sh` → DTS + pontes 5.4→6.12 → One UI vs AOSP → depuração no aparelho**), vamos agora descer para a **engenharia de baixo nível** para você dominar todas as camadas do bring-up do Linux 6.12.

---

## 9. Anatomia do Boot no Galaxy A73 5G (ABL → Linux 6.12 → Android)

Entender **o que acontece nos primeiros segundos depois de apertar o botão Power** é o que separa tentativa e erro de engenharia real de kernel:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Lê boot.img (Image + PROCA magic em 0x28)"]
    A --> C["Lê vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Lê dtbo.img (a73xq-realboot-dtbo.dtbo casado por board-id)"]
    B --> E["2. ABL aplica DTBO sobre DTB (libufdt) e concatena as cmdlines"]
    C --> E
    D --> E
    E --> F["3. Salta para o Image Linux 6.12 (GKI limpo ou AnyKernel3 de terceiros)"]
    F --> G["4. First-Stage Init (carrega módulos do ramdisk, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot espelha /chosen/bootargs -> /firmware/android; monta /data (chaves ICE raw)"]
    H --> I["6. Second-Stage Init (carrega techpack/*.ko + lê ro.boot.* do DT)"]
    I --> J["7. HALs do Android, SurfaceFlinger, Zygote -> Tela Inicial"]
```

### Os 5 "Segredos" sem os quais um Samsung 5.4 não boota Linux 6.12
Configurados em [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) e `modules.options` dentro do ramdisk:

| Configuração | Onde fica | Por que é obrigatória |
| --- | --- | --- |
| **PROCA Magic (`0xecefecef` no offset `0x28`)** | Cabeçalho do `Image` cru (`PROCA_MAGIC=1`) | O ABL da Samsung verifica esses 4 bytes no cabeçalho ARM64 do kernel; sem eles pode rejeitar ou travar o boot. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | O firmware TrustZone (TZ) da era 5.4 não implementa o SHM Bridge do 6.12; deixar ativo causa falhas SCM e panics no TZ. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **Crítico para `/data`!** O firmware 5.4 espera chaves ICE (Inline Crypto Engine) brutas em vez do HWKM do 6.12. Sem isso, `/data` não descriptografa/monta. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Segura o probe dos drivers de áudio/ADSP (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) até o ADSP terminar de subir, evitando condições de corrida no boot. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Ajusta o limiar de subida de frequência da GPU Adreno 642L. |

### Como o `first-stage.py` monta a ordem dos módulos do ramdisk
O [`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) resolve automaticamente quais `.ko` entram no ramdisk de `vendor_boot`:
1. Parte da lista oficial Lahaina da Qualcomm (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. Remove módulos exclusivos do Snapdragon 888 (`SM8350_ONLY`: `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko`, etc.).
3. Adiciona USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`), botões/GPIOs de PMIC (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`) e `exfat_aurora.ko` (ordenado antes de `sdfat.ko`).
4. Percorre `modules.dep` recursivamente para garantir que `modules.load` **sempre carregue dependências antes dos módulos consumidores**.

---

## 10. Exemplos Práticos em C: Portando um Driver 5.4 → 6.12 na Mão

Padrões reais de **antes (Linux 5.4)** vs **depois (Linux 6.12)** que você vai encontrar o tempo todo ao portar drivers Samsung/Qualcomm:

### 1) `remove()` retornando `void`
```c
/* ANTES (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* DEPOIS (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` sem o segundo parâmetro
```c
/* ANTES (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* DEPOIS (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` e `strscpy()`
```c
/* ANTES (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* DEPOIS (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) Registrando uma zona térmica sem trips (exemplo real do [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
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

### 5) Corrigindo `Unknown symbol` em módulos out-of-tree (`KBUILD_EXTRA_SYMBOLS`)
Sempre que um módulo em `techpack/samsung/power/` chama um símbolo exportado por `sec_core.ko` ou `qcom-soc`, o `modpost` precisa dos CRCs desses símbolos. Por isso o [`build.sh`](../build.sh) passa:
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Dica:** Se um módulo falhar ao carregar com `Unknown symbol foo (err -2)` no `dmesg`, verifique três coisas: (1) o módulo provedor está listado **antes** em `modules.load`, (2) `foo` é exportado com `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` no mesmo build de `Module.symvers`, e (3) se o alvo incluir imagens GKI de terceiros, `foo` existe em [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) com CRC idêntico.

---

## 11. Como Ler um Kernel Panic / Crash e Achar a Linha Exata no Código

Quando o kernel trava e o `dmesg` ou `/sys/fs/pstore/console-ramoops-0` mostra:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Encontre o **arquivo `.c` e a linha exata** usando o binário **sem strip** (com símbolos de debug):
```bash
# Para crash dentro do núcleo do kernel (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# Para crash dentro de um módulo .ko (use o .ko sem strip, NÃO o stripado em out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### Decodificando os códigos de erro mais comuns no `dmesg`:
- **`-ENOENT (-2)`:** arquivo de firmware ausente (verifique `firmware_class.path` na cmdline e `/vendor/firmware*`) ou símbolo ausente no kernel (`Unknown symbol`).
- **`-ENOTTY (-25)`:** ioctl não suportado (por exemplo, o motivo pelo qual o RILD da Samsung precisava de `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` no `af_qrtr.c`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** propriedade ausente no DTS ou valor fora da faixa esperada.
- **`-EBUSY (-16)`:** conflito de recurso (ex.: dois drivers disputando o mesmo GPIO/pinctrl, ou UDC ocupado).
- **`-EPROBE_DEFER (-517)`:** o driver está aguardando outro provedor (clock, regulador, IIO, barramento) — se ficar travado para sempre, inspecione `cat /sys/kernel/debug/devices_deferred`!

---

## 12. Manutenção Contínua: Como Evoluir o Kernel no Futuro

### Como adicionar uma nova opção Kconfig com segurança
1. Para opções do núcleo GKI (ex.: `CONFIG_THERMAL_STATISTICS=y`), adicione em [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. Para opções de módulos do SoC SM7325, adicione em [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. Teste a mesclagem antes de compilar:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. No GitHub Actions, qualquer alteração em `arch/arm64/configs/` gira automaticamente a chave de cache `aurora-base` e dispara um rebuild limpo do GKI.

### Mantendo `oneui` e `aosp` sincronizadas sem esforço
- Faça correções compartilhadas de kernel/drivers na branch **`oneui`** em commits limpos e focados.
- Leve-as para a branch **`aosp`** com `git cherry-pick <hash>` (apenas os 11 arquivos da Seção 6 devem diferir entre as branches).
- Em commits somente de documentação (`README.md`, `docs/`), inclua `[skip ci]` no título do commit para o CI não gastar minutos de build à toa.

---

## 13. Engenharia KMI Estrita do GKI `android16-6.12` (Suporte a AnyKernel3 de Terceiros)

A partir do **Aurora Kernel v1.9**, tanto a branch **`oneui`** quanto a **`aosp`** unificam **100% de compatibilidade estrita com a KMI `android16-6.12`** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`). Isso significa que absolutamente todo `.ko` dentro de `vendor_boot.img` importa apenas símbolos exportados pela ABI congelada `android16-6.12` do Google, permitindo flashear imagens GKI oficiais do Google, **WildKernels**, **KernelSU-Next** ou **SUSFS** (`AnyKernel3.zip` / `Image`) diretamente por cima do `boot.img` sem erros de `Unknown symbol`.

### Como o Aurora atingiu 100% de limpeza na KMI (zero regressões de recursos)

1. **Alinhamento de Toolchain e CRCs:**
   - Usa o **`clang-r536225`** oficial do `android16-6.12`, passa **`KBUILD_GENDWARFKSYMS_STABLE=1`** e **`-D__ANDROID_COMMON_KERNEL__`**, e valida os CRCs do `Module.symvers` via [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py).
   - Desabilita `CONFIG_RUST_INLINE_HELPERS` em `a73xq_gki.fragment` para que o Rust 1.82.0 (`rustup`, LLVM 19.1.1) gere `.o` diretamente em vez de entregar bitcode LLVM 19.1.1 para o `clang-r536225` (LLVM 19.0.1), o que antes compilava errado `__ashmem_init` e causava kernel panic aos 0,43 s.

2. **Eliminação de todas as chamadas `__symbol_get()` / `__symbol_put()` em `techpack/`:**
   - `__symbol_get` / `__symbol_put` são removidos em kernels GKI estritos. O Aurora substituiu cada gancho entre módulos por registro direto (push) ou ponteiros fracos em inicializador de dados seguros para arm64 (`R_AARCH64_ABS64`):
     - `msm_drm` ↔ `dev_ril_bridge`: `msm_drm` exporta `ss_a52_drb_set_registrar()`, e `dev_ril_bridge_init()` envia `register_dev_ril_bridge_event_notifier`.
     - `sec_common_fn` ↔ `vbus_notifier`: `sec_common_fn` exporta `sec_input_vbus_bind_ops()`, e `vbus_notifier_init()` envia as operações do notificador VBUS (mantendo o modo de rejeição de ruído do carregador).
     - `adsp_factory_dlkm` ↔ `sec_vibrator`: carrega `sec_vibrator.ko` + `dc_vibrator.ko` logo antes de `adsp_factory_dlkm.ko` para vínculo direto.
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`: vincula `sched_set_boost()` via ponteiro fraco `R_AARCH64_ABS64` (`sched-walt.ko` sobe antes nos seeds de 1º estágio).

3. **Substituição dos últimos 15 símbolos fora da KMI em 7 módulos:**
   - `msm_kgsl.ko`: acessa `governor`/`available_governors` do devfreq via `kernfs_find_and_get()` + `sysfs_ops` exportados na KMI em vez de `filp_open`/`kernel_read`/`kernel_write`.
   - `adsp_factory_dlkm.ko`: implementa `filp_open`/`vfs_read`/`vfs_write` em `compat612.h` usando `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` exportados na KMI (com `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`).
   - `a52sxq_bwcompat.ko`, `a52sxq_dsp_boot.ko`, `a52sxq_vrr_state.ko`: faz inline de `kernfs_get()` e `kobject_get_unless_zero()`; troca `device_reprobe()` por `device_release_driver()` + `device_attach()` exportados na KMI.
   - `sdfat.ko`: faz inline de `vfs_parse_fs_param_source()` e monta o `fs_context` de destino usando `put_fs_context()` / `module_put()` + `init_fs_context`.
   - `platform_dlkm.ko`: faz inline de `snd_power_wait()` usando `snd_power_ref`/`unref`/`get_state`.

4. **Espelhamento de Bootargs para Imagens GKI de Terceiros com 2048 bytes ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)):**
   - O ABL da Samsung anexa ~2,6 KiB de parâmetros `androidboot.*` após a cmdline do DTB e do `vendor_boot` (~3,6 KiB ao todo). Imagens GKI padrão de terceiros usam `COMMAND_LINE_SIZE=2048` e cortam `/proc/cmdline`, perdendo `ro.boot.em.model`, `ro.boot.rp` (necessário para `wifi_firmware.rc` montar o firmware WPSS do Wi-Fi) e `ro.boot.bootloader` (fazendo o `libinit` do `sm7325-common` cair para A52s).
   - O `a52sxq_dsp_boot.ko` lê o `/chosen/bootargs` intacto direto da Device Tree viva durante o `first_stage_init` e espelha cada `androidboot.<chave>=<valor>` em `/firmware/android/<chave>` usando APIs OF exportadas na KMI (`of_chosen`, `of_find_node_opts_by_path`, `of_get_property`, `of_get_child_by_name`, `of_add_property`), garantindo que o `init` de segundo estágio popule todas as propriedades `ro.boot.*` corretamente.

5. **Driver exFAT Out-of-Tree Limpo na KMI (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)):**
   - Empacota o `fs/exfat` corrigido do Aurora (`exfat_dir_readahead` + `blk_start_plug`) como módulo vendor limpo na KMI carregado antes do `sdfat.ko` no `first_stage_init`.
   - No `module_init()`, ele desregistra o sistema de arquivos `exfat` embutido sem patch do GKI e se registra como `exfat` (usando nomes dedicados de cache SLUB para evitar colisões), mantendo a listagem rápida de pastas no cartão SD mesmo com imagens GKI AnyKernel3 de terceiros.

6. **Auditoria Automática no Empacotamento e CI ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)):**
   - Roda automaticamente no `package-zip.sh` e no GitHub Actions, auditando cada `.ko` empacotado na ordem exata do `modules.load` contra [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg).

### Matriz de Compatibilidade com GKI AnyKernel3 de Terceiros
| Alvo | Status | Observações |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **Estável** | Verificado com imagens GKI `android16-6.12` de terceiros (ex.: `android16-6.12 KMI 7` via AnyKernel3). |
| **`oneui` (One UI 9)** | **Verificado** | Funciona tanto com o `boot.img` do Aurora quanto com imagens GKI `android16-6.12` AnyKernel3 de terceiros. |
| **`oneui` (One UI 8)** | **Manter `boot.img` do Aurora** | O build `oneui` do próprio Aurora funciona normalmente na One UI 8, mas imagens GKI AnyKernel3 de terceiros travam na animação de boot na One UI 8. |
| **LTS não congelado / Outra versão principal** | **Não suportado** | Builds LTS não congelados (ex.: `6.12.117 LTS`) ou outras versões principais (ex.: `6.18-android17`) quebram `module_layout` / CRCs de símbolos KMI no `first_stage_init`. |

Com este manual completo de engenharia de ponta a ponta, qualquer pessoa consegue entender, depurar e evoluir o Linux 6.12 no Galaxy A73 5G de forma totalmente independente!

---

## 14. Como a One UI (8 e 9) e a Biometria Funcionam Estáveis no Linux 6.12 GKI

Uma dúvida recorrente entre desenvolvedores de kernel é: *"Como a One UI da Samsung, os serviços do sistema/Knox e a biometria óptica funcionam estáveis no Linux 6.12 se o aparelho saiu de fábrica no Linux 5.4 com blobs proprietários?"*

### 1. Drivers GPL Abertos da Samsung vs. Blobs Fechados de Userspace
- **Os drivers de kernel da Samsung não são fechados:** pela licença GPLv2, a Samsung publica todo o código-fonte em C dos drivers de kernel (`opensource.samsung.com`). O Aurora não usa nenhum `.ko` pré-compilado — todos os drivers (`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`) foram portados em C do Linux 5.4 para as APIs do Linux 6.12 (`proc_ops`, `class_create`, timers/folios novos, hooks compatíveis com KMI sem `symbol_get()`) e compilados *out-of-tree* dentro do `vendor_boot.img`.
- **Por que os HALs fechados continuam funcionando:** os blobs proprietários (`/vendor/lib64/*` para câmera, áudio, biometria, sensores, RIL, energia) rodam no **userspace**, os firmwares (`a660_gmu.bin`, modem, ADSP, WCN6750, Venus) rodam nos **coprocessadores** e os Trusted Apps (Keymaster, Gatekeeper, biometria) rodam na **TrustZone**. Nenhum deles acessa structs internos do kernel — a conversa ocorre exclusivamente via **`/sys`, `/dev` e `ioctl`**. Mantendo exatamente os mesmos caminhos sysfs, nós `/dev` e ioctls do 5.4, a One UI 8 e 9 roda de forma nativa e estável.

### 2. Módulos de Compatibilidade com o Framework da One UI (`techpack/samsung/oneui/`)
O `system_server`, o `vold` e o SSRM/HyPer da One UI exigem interfaces específicas da Samsung. O Aurora carrega esses módulos em ordem determinística no `first_stage_init` (e pula automaticamente os módulos `ONEUI_ONLY` nos builds `aosp`):
- **`freecess.ko`** — congelador de processos usado pelo gerenciamento de segundo plano da One UI.
- **`sdp_dek.ko`** — interface Knox Sensitive Data Protection (SDP) esperada pelo `vold` / armazenamento.
- **`sec_argos.ko`, `input_booster.ko`, `cpufreq_limit.ko`** — afinidade de IRQ/rede, boost de toque e limites térmicos/DVFS (combinados com correspondência da frequência mais próxima em `gpu_max_clock` para que escritas legadas do SSRM/HyPer nunca falhem com `-ERANGE`).
- **`a52sxq_vrr_state.ko`, `sec-battery.ko` (`s2mu106` + `sm5451`), `ufs_sec_sysfs.ko`, `blk_sec_stats.ko`, `exfat_aurora.ko` / `sdfat.ko`, `hid-samsung.ko`** — estado de 120 Hz VRR, telemetria completa de bateria/carga rápida, saúde do UFS e exFAT rápido.

### 3. Biometria Óptica sob a Tela e Ponte com a TrustZone 5.4
A biometria quase nunca falha só pelo driver do sensor — 4 camadas precisam alinhar juntas:
1. **Ponte com a TrustZone / TEE antiga (`techpack/secure/`):** o firmware original da TZ não é modificado; o Aurora conecta o Linux 6.12 à ABI 5.4 da TZ via **`qseecom_dlkm.ko`**, **`smcinvoke_dlkm.ko`**, **`ioncompat.ko`** (traduzindo alocações ION antigas esperadas pelos TAs/HALs 5.4 para os heaps DMA-BUF do 6.12) e **`qcom_scm a52_no_shm_bridge=1`** (desativando SHM Bridge não suportado pela TZ 5.4), além de bloquear módulos incompatíveis (`tz_log_dlkm`, `smmu_proxy_dlkm`).
2. **Sensor + Sysfs Samsung (`techpack/samsung/fingerprint/`):** **`fingerprint.ko`** (Goodix GW9558X SPI/GPIO/reguladores) + **`fingerprint_sysfs.ko`** expondo `/sys/class/fingerprint/*` para o HAL de biometria.
3. **Display HBM & Máscara Óptica (`techpack/display/`):** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` sincronizam o modo de alto brilho (HBM) do leitor óptico nos 4 painéis AMOLED do A73.
4. **Criptografia Inline do UFS (`ICE_RAW=1`):** `qcom_ice a52_no_hwkm=1` e `ufshcd_crypto_qti a52_raw_keys=1` mantêm a criptografia FBE do `/data` funcionando com a TZ 5.4 sem exigir HWKM.

### 4. Quirks de Bootloader Samsung, RIL e Memória
- **`COMMAND_LINE_SIZE=4096` + espelhamento de `/chosen/bootargs`:** evita o corte dos ~3,2 KiB de cmdline do ABL da Samsung (e o `a52sxq_dsp_boot.ko` espelha `androidboot.*` em `/firmware/android` até em imagens GKI de terceiros com limite de 2048 bytes).
- **Magic do PROCA (`0xecefecef` em `Image+0x28`):** compatibilidade com a checagem de cabeçalho do boot Samsung.
- **Correção de IMEI no 1º boot da One UI:** ioctl `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` portado no `af_qrtr.c` para handshake completo do modem.
- **Multi-zRAM + Writeback do Linux 6.12:** empacota o par nativo GKI 6.12 `zsmalloc.ko` + `zram.ko` (`CONFIG_ZRAM_MULTI_COMP=y`, `CONFIG_ZRAM_WRITEBACK=y`, `CONFIG_ZRAM_ANDROID_IOCTL=y`) no lugar da cópia legada do `qcom-soc`.

---

## 15. Créditos e Reconhecimentos (Base `a52s` / `a52sxq` e SM7325)

- [**@kusti420**](https://github.com/kusti420) — Fundação do bring-up Linux 6.12 no SM7325 / Galaxy A52s 5G (`a52sxq`) e todos os componentes `a52*` / `a52sxq*`.
- [**@Simon1511**](https://github.com/Simon1511) — Kernel AOSP LineageOS `sm7325` / `a73xq` e adaptações de UDFPS/HBM.
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Referência Nova-Kernel SM7325.
- [**@utkustnr**](https://github.com/utkustnr) — Referência MCK.
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA.
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Port do Aurora Kernel para Galaxy A73 5G (`a73xq`), engenharia KMI GKI estrita e manutenção.
