# Ամբողջական ուղեցույց. Ինչպես գործարկել, հասկանալ և կառուցել Linux 6.12-ը Galaxy A73 5G-ի վրա (`a73xq` — Aurora Kernel)

Այս փաստաթուղթը պարունակում է **յուրաքանչյուր տեխնիկական մանրամասնություն** այն մասին, թե ինչպես է **Aurora Kernel v2.1 (Linux 6.12.97)** միջուկը գործարկվել, ամրապնդվել խիստ GKI KMI համատեղելիության համար և կառուցվել **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** սարքի համար՝ թե՛ **One UI (One UI 8 և 9)**, թե՛ **AOSP / LineageOS** համակարգերի համար (ստուգված **Axion Android 16** և **LineageOS 24 / Android 17** համակարգերի վրա)։

Այն գրված է այնպես, որ **յուրաքանչյուրը** կարողանա սովորել, վերարտադրել, փոփոխել և վրիպազերծել ամեն ինչ **քայլ առ քայլ և ինքնուրույն**։

---

## 1. Ինչպե՞ս է 2022 թվականի հեռախոսը (Linux 5.4) աշխատում Linux 6.12-ով

Galaxy A73 5G-ն օգտագործում է **Qualcomm Snapdragon 778G (`SM7325` / կոդային անունը՝ `yupik`)**, որը թողարկվել է **Linux 5.4**-ով։ Սովորաբար գրեթե անհնար է հեռախոսը զրոյից ուղիղ 5.4-ից տեղափոխել 6.12. այն, ինչ դա հնարավոր է դարձնում SM7325-ի վրա, նրա քույր IoT չիպն է՝

- Qualcomm-ը արտադրում է արդյունաբերական/IoT **QCM6490 (`yupik-iot` / `katmai`)** չիպը, որը գործնականում կիսում է **նույն սիլիկոնը**, ինչ Snapdragon 778G-ն (`SM7325`)։
- Քանի որ QCM6490-ն ունի երկարաժամկետ IoT աջակցություն, Qualcomm-ը (**CodeLinaro / CLO**) պաշտոնապես պահպանել է դրա SoC դրայվերները մինչև **Linux 6.12**։
- Aurora Kernel-ը միավորում է **3 հիմնասյուն**.
  1. **GKI միջուկ (Core).** Google Android Common Kernel (**ACK `android16-6.12-2026-12_r7`**, Linux `6.12.97`, KMI 7)՝ համապատասխանեցված խիստ `android16-6.12` KMI-ին (`gki/aarch64/abi.stg`)։
  2. **SoC դրայվերներ (`SM7325` / `QCM6490`).** `techpack/qcom-soc/` + Qualcomm `techpack/` ծառեր (Adreno 642L GPU, MSM DRM Display, Spectra տեսախցիկ, Bolero/Q6 աուդիո, Venus վիդեո, WCN6750 Wi-Fi/BT, DataIPA/RMNET մոդեմ, SecureMSM)։
  3. **Galaxy A73 5G սարքի (Board) դրայվերներ (`techpack/samsung/` + DTS).** S2MU106 + SM5451 (լիցքավորիչ/մարտկոցի չափիչ/MUIC/USB-PD/LED-ներ), Synaptics S3908 սենսորային էկրան (VBUS լիցքավորիչի աղմուկի ճնշման ռեժիմով), A73-ի բոլոր 4 AMOLED վահանակները, Goodix GW9558X օպտիկական մատնահետքի սենսոր, Cirrus Logic CS35L41 ստերեո ուժեղացուցիչներ, NXP PN547 NFC, թրթռիչ (vibrator), ADSP սենսորներ և `exfat_aurora.ko`։

> [!NOTE]
> **Ինչո՞ւ պահոցը չի պարունակում Linux-ի 1.3 միլիոն commit-ները։**
> Linux + ACK 6.12-ի ամբողջական git պատմությունը գերազանցում է **4 ԳԲ**-ը, բախվում է GitHub-ի push/pack սահմանափակումներին և դանդաղեցնում է կլոնավորումը Termux-ի և CI-ի վրա։ Aurora-ն սկսվում է **4 մաքուր շերտավորված բազային commit-ից** (`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → A73 դրայվերներ/DTS + `build.sh` + CI), և դրանից վերև կատարված յուրաքանչյուր փոփոխություն ունի սովորական commit առ commit պատմություն։

---

## 2. Ամբողջական ճանապարհային քարտեզ. Ինչպես զրոյից գործարկել Linux 6.12-ը (7 փուլ)

Եթե ցանկանում եք սովորել, թե ինչպես **առաջին օրվանից գործարկել Linux 6.12-ը 5.4 Qualcomm/Samsung սարքի վրա**, հետևեք այս 7 իրական ինժեներական փուլերին՝

### Փուլ 1 — Գտնել Linux 6.12 SoC հիմք
- Ստուգեք՝ արդյոք ձեր SoC-ն (կամ քույր IoT չիպը) ունի պաշտոնական 6.12 աջակցություն Qualcomm CLO-ում (SM7325-ի համար՝ **QCM6490 / `yupik-iot`**)։
- Հավաքեք **Google ACK `android16-6.12`**, **CLO `qcom-soc` 6.12** ծառը և դրա վենդորային կոնֆիգուրացիայի ֆրագմենտը (`lahaina_perf.fragment`)։

### Փուլ 2 — Կիրառել նվազագույն փոփոխություններ ACK միջուկում (պահել GKI-ն մաքուր)
Aurora Kernel-ում ACK միջուկը մնում է գրեթե ամբողջությամբ անձեռնմխելի, որպեսզի պահպանվի խիստ `android16-6.12` GKI համատեղելիությունը (սա է նաև պատճառը, որ **KernelSU LKM**-ը և երրորդ կողմի `AnyKernel3` GKI պատկերներն աշխատում են միանգամից՝ առանց միջուկի ներսում որևէ պատչի)։ Aurora-ի սեփական `Image`-ում կա ընդամենը 2 հիմնական փոփոխություն՝
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h). սահմանել `COMMAND_LINE_SIZE`-ը **`4096`** — Samsung-ի ABL բեռնիչը (bootloader) ավելացնում է ~3.2 ԿիԲ bootargs, մինչդեռ Linux-ի լռելյայն `2048`-ը կտրում է դրանք։ *(Երրորդ կողմի 2048-բայթանոց GKI պատկերների համար `a52sxq_dsp_boot.ko`-ն նաև հայելավորում է չկտրված `/chosen/bootargs`-ը `/firmware/android`-ում — տե՛ս Բաժին 13։)*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c). exFAT պանակների նախաընթերցման (readahead) + `blk_start_plug` օպտիմալացում՝ Android/Samsung պահեստում SD քարտի պանակների արագ ցուցադրման համար։ *(Երրորդ կողմի չպատչավորված GKI պատկերների համար Aurora-ն տրամադրում է նաև ծառից դուրս KMI-մաքուր **`exfat_aurora.ko`** մոդուլը — տե՛ս Բաժին 13։)*

### Փուլ 3 — Կառուցել մաքուր GKI (`out/gki`) + նախապատրաստել `qcom-soc` (`out/lahaina`)
- Կարգավորեք ճշգրիտ `android16-6.12` գործիքաշարը (toolchain) (**`AOSP Clang r536225`**, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`)։
- Կառուցեք `Image` + `Module.symvers`-ը `out/gki`-ում (`gki_defconfig` + `vendor/a73xq_gki.fragment`)՝ օգտագործելով **`KBUILD_GENDWARFKSYMS_STABLE=1`** և **`-D__ANDROID_COMMON_KERNEL__`**, և անջատեք `CONFIG_RUST_INLINE_HELPERS`-ը (կանխում է LLVM 19.1.1 rustc bitcode-ի և LLVM 19.0.1 clang-ի սխալ կոմպիլյացիան `__ashmem_init`-ում)։
- Գործարկեք **`qcom-soc` նախապատրաստումը (staging)** (`ensure_soc_staging()`՝ `build.sh`-ում). պատրաստում է `drivers/`, `net/` և `techpack/qcom-soc/common_sources.bzl`-ից ֆայլերը `out/soc-repo-staging`-ում, վրայից տեղադրում է `techpack/qcom-soc/`-ը և կիրառում **3 համատեղելիության diff**՝
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Կարգավորեք `out/lahaina`-ն `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`-ով, կառուցեք SM7325 SoC մոդուլները և կառուցեք `yupik.dtb`-ն սիմվոլներով (`DTC_FLAGS=-@`)։

### Փուլ 4 — Հավաքել Device Tree-ն (DTB + DTBO) և 5.4 → 6.12 ծրագրակազմի (Firmware) կամուրջները
- Արդյունահանեք գործարանային (stock) DTB/DTBO-ն հեռախոսից և կազմակերպեք սարքի հանգույցներն ըստ ենթահամակարգերի՝ `arch/arm64/boot/dts/samsung/a73xq/` պանակում։
- Միշտ ստուգեք overlay-ները `fdtoverlay`-ով և `ufdt-host/check.sh`-ով (մոդելավորում է Samsung ABL-ի ստուգումը **նախքան** սարքի վրա գրելը (flashing))։
- Կիրառեք 5.4 ծրագրակազմի կամուրջների ուղղումները (մանրամասնված են Բաժին 5-ում և Բաժին 9-ում)։

### Փուլ 5 — Առաջին բեռնում (First-Stage Mount + Կոնսոլ)
- **Գործարկման (bring-up) ոսկե կանոնը.** երբեք մի՛ փորձեք առաջին օրը միացնել տեսախցիկը, աուդիոն և Wi-Fi-ը։
- `vendor_boot` առաջին փուլի ramdisk-ում տեղադրեք միայն այն նվազագույն մոդուլները, որոնք անհրաժեշտ են UFS-ը (`/system`, `/vendor`, `/data`) միացնելու (mount) և ADB-ին հասնելու համար՝ ժամացույցներ (`clk_qcom`, `gcc_sc7280`), կարգավորիչներ (regulators), RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm` և PON/watchdog։
- Եթե միջուկը վթարվում է (panic) նախքան ADB-ն, TWRP-ից վերցրեք `/sys/fs/pstore` կամ `sec_log`։

### Փուլ 6 — Տեղափոխել սարքի դրայվերները (`techpack/`) մեկական ենթահամակարգով
Երբ հեռախոսը բեռնվում է, և դուք ունեք `dmesg` + `logcat`, միացրեք ենթահամակարգերը հետևյալ հերթականությամբ՝
1. **Էկրան + Սենսորային շերտ (Display + Touch)** (տեսողական ելք + փոխազդեցություն + VBUS լիցքավորիչի աղմուկի ճնշում)։
2. **Սնուցում / Մարտկոց / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`)։
3. **GPU (`msm_kgsl`) + Վիդեո (`msm-vidc`՝ `.mdt`-ով) + Աուդիո (Bolero + Cirrus CS35L41)**։
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Մոդեմ (`dataipa`, `datarmnet`, `dev_ril_bridge`, QRTR SSR ioctl)**։
5. **Տեսախցիկ (Spectra 6.12) + Օպտիկական մատնահետք (Goodix GW9558X) + NFC (PN547) + Սենսորներ (ADSP)**։

> [!TIP]
> **Linux 5.4 → 6.12 դրայվերների API ամենահաճախ հանդիպող փոփոխությունները, որոնց կհանդիպեք տեղափոխման ընթացքում.**
> - `platform_driver.remove`-ը և `i2c_driver.remove`-ն այժմ վերադարձնում են `void` (ոչ թե `int`)։
> - `i2c_driver.probe`-ն ընդունում է միայն `(struct i2c_client *)` (առանց `const struct i2c_device_id *`)։
> - `class_create("name")`-ն այլևս չի ընդունում `THIS_MODULE`։
> - `strlcpy()`-ն հեռացվել է → փոխարինեք `strscpy()`-ով։
> - Հին `of_get_named_gpio` → անցեք `gpiod`-ի կամ թարմացված օգնական ֆունկցիաների։
> - Առանց շեմի ջերմային գոտիներ (Tripless thermal zones) → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`։
> - Խիստ GKI KMI մոդուլները պետք է խուսափեն `__symbol_get()`/`__symbol_put()`-ից և անհրաժեշտության դեպքում ներմուծեն `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` (տե՛ս Բաժին 13)։

### Փուլ 7 — ROM հարմարեցումներ, խիստ KMI աուդիտ, մեկ կառուցման սկրիպտ և CI
- Պահեք One UI-ի և AOSP-ի տարբերությունները նվազագույն և կենտրոնացված (ընդամենը 11 ֆայլ երկու ճյուղերի միջև)։
- Ավտոմատ կերպով ստուգեք յուրաքանչյուր փաթեթավորված `.ko` մոդուլ `gki/aarch64/abi.stg`-ի նկատմամբ `scripts/aurora/check-kmi-modules.py`-ի միջոցով։
- Փաթաթեք յուրաքանչյուր փուլ մեկ վերարտադրելի `build.sh`-ի մեջ և կարգավորեք GitHub Actions-ը (`.github/workflows/build.yml`)՝ փուլային քեշավորմամբ և ավտոմատ հրապարակմամբ **GitHub Releases**, **GitHub Actions Artifacts** և **Gofile** հարթակներում։

---

## 3. GKI 2.0 ճարտարապետություն և `build.sh`-ի 14-փուլանոց ամբողջական քարտեզ

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 ծառից դուրս techpack/ մոդուլային փուլեր (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB ուղղումներ + DTBO ufdt + check-kmi-modules.py + ramdisk + TWRP ZIP)"]
```

### Կոնֆիգուրացիայի ֆայլեր (ինչո՞ւ չկա մեկ մոնոլիտ `a73xq_defconfig`)
| Ֆայլ | Նշանակություն |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Պաշտոնական Google GKI հիմք (պահվում է անձեռնմխելի)։ |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora GKI վերասահմանումներ (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, LZ4 լռելյայն ZRAM, `CONFIG_THERMAL_STATISTICS=y`, `# CONFIG_RUST_INLINE_HELPERS is not set`՝ LLVM 19.1.1/19.0.1 `__ashmem_init` panic-ը կանխելու համար)։ |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Միացնում է SM7325 SoC մոդուլները (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m` և այլն) միայն `out/lahaina`-ում։ |

### [`build.sh`](../build.sh)-ի յուրաքանչյուր փուլ՝ ըստ կախվածության հերթականության
1. **`gki`** — Կառուցում է Linux 6.12 GKI `Image` + GKI մոդուլները (`out/gki`)՝ `clang-r536225`-ով, `KBUILD_GENDWARFKSYMS_STABLE=1`-ով և `-D__ANDROID_COMMON_KERNEL__`-ով՝ համընկնելով պաշտոնական `android16-6.12` KMI CRC-ների հետ (`scripts/aurora/check-kmi.py`)։
2. **`config`** — Միավորում է `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment`-ը `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`-ով, գործարկում է `modules_prepare` և կապում `Module.symvers`/`vmlinux`-ը `out/gki`-ից `out/lahaina`։
3. **`soc`** — Նախապատրաստում է `out/soc-repo-staging`-ը (3 պատչերով) և կառուցում SM7325 `qcom-soc` մոդուլները (ներառյալ `af_qrtr.c`-ն՝ Samsung-ի `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` մոդեմի SSR ioctl-ով)։
4. **`dtbs`** — Կառուցում է բազային `yupik.dtb`-ն (`DTC_FLAGS=-@`)։
5. **`collect`** *(և `hydrate`՝ քեշավորված CI-ի համար)* — Հավաքում է `Image`, `yupik.dtb`, մաքրված (stripped) մոդուլները և `out/sdk`-ն։
6. **`secure`** — `ioncompat` + `securemsm`։
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 A73 AMOLED վահանակ, արտահանում է `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L, KMI-մաքուր `kernfs_find_and_get` devfreq մուտք)։
8. **`touch`** — `sec_core` (`SEC_INPUT_VBUS=1`-ով և `sec_input_vbus_bind_ops()`-ով) + Synaptics S3908 (լիցքավորիչի աղմուկի ճնշման ռեժիմ) + `sec_vibrator` + `dc_vibrator`։
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko` (5 ԳՀց կարգավորիչ պահեստային անցումով չաջակցվող երկրի կոդերի համար, ինչպիսիք են `SY` → `AE`, ինչպես նաև ապակողպված 5 ԳՀց Wi-Fi + Մոբայլ Հոթսփոթ համատեղ աշխատանքով)։
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (կիրառում է [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf)-ը և [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf)-ը անմիջապես միջուկի տարածքում՝ առանց SELinux մերժումների, և `first_stage_init`-ի ժամանակ հայելավորում է `/chosen/bootargs` `androidboot.*`-ը `/firmware/android`-ում)։
11. **`power`** — A73-ի սնուցման ամբողջական ստեկ (`A73=1`). `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, լիցքավորիչ, pmeter, մարտկոցի չափիչ, MUIC, USB-PD, LED-ներ), `sm5451-charger`, `a52sxq_usb_glue` (extcon կամուրջ դեպի `dwc3-msm`), `usb_notify_layer` (փոխանցում է VBUS ծանուցիչի ops-ը `sec_common_fn`-ին), `sec_thermistor` (Samsung sysfs + `ap-therm`/`pa-therm`/`wf-therm` ջերմային գոտիներ), `s2mpb03`։
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`։
13. **`video`** — Venus/iris2 `msm-vidc.ko` (բաժանված `.mdt` ծրագրակազմի բեռնիչ)։
14. **`fingerprint`** — Goodix GW9558X օպտիկական էկրանային մատնահետքի սենսոր (UDFPS)։
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (փոխանցում է DRB ծանուցիչը `msm_drm`-ին)։
16. **`nfc`** — NXP PN547 `nfc_sec.ko`։
17. **`sensors`** — `adsp_factory_dlkm.ko` (KMI-մաքուր VFS փաթաթող շերտ + ուղիղ կապ `sec_vibrator`-ի հետ)։
18. **`oneui`** — One UI համատեղելիության մոդուլներ + **`exfat_aurora.ko`** (ծառից դուրս KMI-մաքուր exFAT դրայվեր՝ պանակների նախաընթերցմամբ + `blk_start_plug`) + բնիկ Linux 6.12 `ntfs3.ko`։
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`։
20. **`zip`** — Գործարկում է `scripts/aurora/package-zip.sh`-ը (ներառյալ խիստ KMI աուդիտը `scripts/aurora/check-kmi-modules.py`-ի միջոցով)։

---

## 4. A73 Device Tree ֆայլերի ամբողջական ցանկ (`arch/arm64/boot/dts/samsung/a73xq/`)

| Ֆայլ | Ինչ է կարգավորում |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Հիմնական սարքի overlay, որը միաձուլվում է `yupik.dtb`-ի մեջ (`vendor_boot`)։ |
| `a73xq-realboot-dtbo.dts` | Վերջնական սարքի DTBO, որը փաթեթավորվում է `dtbo.img`-ի մեջ (համադրվում է ABL `qcom,board-id`-ով)։ |
| `a73xq-power.dtsi` | S2MU106 + SM5451 PMIC-ներ, մարտկոցի աղյուսակներ, MUIC/USB-PD, `sec_pa/ap/wf_thermistor` և ADC կոնտակտներ (PM7325 GPIO1/3/4)։ |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 firmware տարբերակ ըստ `lcd_id`-ի, `support_fod`, `support_vrr`, `support_vbus_notifier` (`support_dex_mode` միայն `oneui`-ում)։ |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | A73-ի բոլոր 4 AMOLED վահանակները, DSI ժամացույցները և SDE/HBM կարգավորումները։ |
| `a73xq-audio.dtsi` | Cirrus Logic CS35L41 ստերեո ուժեղացուցիչներ (`18-0040`, `18-0041`) + Bolero/WCD938x երթուղավորում։ |
| `a73xq-camera.dtsi` | Բոլոր 6 տեսախցիկների սենսորները (108 ՄՊ + OIS + S2MPB03 PMIC)։ |
| `a73xq-fingerprint.dtsi` | Goodix GW9558X ենթաէկրանային օպտիկական սենսոր։ |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) և Bluetooth (`bt/bt-node.dtsi`)։ |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP։ |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC, DC թրթռման շարժիչ, Argos ցանցային կարգավորում։ |

---

## 5. 6-քայլանոց փաթեթավորման հոսքագիծ ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Միջուկի `Image`.** ստուգում է `COMMAND_LINE_SIZE=4096`-ի առկայությունը `System.map`-ում։
2. **Միաձուլված A73 DTB (`vendor_boot.dtb`).**
   - Միաձուլում է `a73xq-bringup-overlay.dtbo`-ն `yupik.dtb`-ի մեջ։
   - Գործարկում է [`dt-fix.sh`](../scripts/aurora/dt-fix.sh)-ը (հեռացնում է SCMI `protocol@80`/`81`-ը, որպեսզի `qcom-pmu-lib`/`memlat`-ն աշխատեն AP ռեժիմում, ուղղում է L3 EPSS շեղումը `0x0920` → `0x90`)։
   - Գործարկում է [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py)-ը (սահմանում է `THERMAL_NO_LIMIT = 0xffffffff`)։
   - Գործարկում է `ipa-iova-fix.sh`-ը (IPA IOVA ուղղում)։
   - `/chosen/bootargs`-ի մեջ ներարկում է **`android_arch_task_struct_size=512`** (պարտադիր է, որպեսզի WALT-ը չվնասի `task_struct`-ը և չառաջացնի bootloop), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`։
3. **Լրացված (Padded) DTBO (`dtbo.img`) + ABL վավերացում (`ufdt-host/check.sh`).**
   - Լրացնում է DTBO-ն և գործարկում նույն `libufdt` overlay ստուգիչը, որն օգտագործում է Samsung/Qualcomm ABL-ը՝ նախքան սարքի վրա գրելը կոտրված overlay-ները հայտնաբերելու համար։
4. **Վենդորային cmdline (`vendor-cmdline.txt`) և մաքրված բազային Ramdisk.**
   - Բազային `vendor_boot-base.img`-ից **հեռացված են 94 հնացած 5.4.302 մոդուլներ** (չափը 8.00 ՄԲ-ից նվազեցնելով մինչև 1004 ԿԲ՝ միաժամանակ պահպանելով `header_version=3`, `first_stage_ramdisk/fstab.qcom` և Synaptics S3908 սենսորային էկրանի բոլոր 4 firmware-ները)։
   - Սահմանում է `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `androidboot.a52sxq.k612vb=1` (պահանջվում է One UI `netbpfload.rc`-ի կողմից, որպեսզի 5.4-ի `netbpfload_a52b`-ի փոխարեն գործարկվի Tethering APEX-ի `netbpfload`-ը՝ կանխելով `netd1shot-fail`-ը), `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`։
   - **`aosp`**-ի վրա նաև փոխանցում է **`androidboot.verifiedbootstate=orange`**, որպեսզի `init`-ը ճանաչի ապակողպված սարքը (վերասահմանելով Samsung ABL-ի դատարկ `androidboot.verifiedbootstate=`-ը) և բեռնի `/debug_ramdisk/adb_debug.prop`-ը (`ro.bpf.kver_override=6.12.97`)՝ ուղղելով `netd1shot-fail`-ը LineageOS 24 / Android 17-ում։
5. **Առաջին փուլի մոդուլների ramdisk (`first-stage.py` + `a52boot`) + խիստ KMI աուդիտ (`check-kmi-modules.py`).**
   - Հաշվարկում է ճշգրիտ `depmod`/`modules.load` հերթականությունը առաջին և երկրորդ փուլի մոդուլների համար (`exfat_aurora.ko`-ն բեռնելով `sdfat.ko`-ից առաջ, իսկ `sec_vibrator.ko` + `dc_vibrator.ko`-ն՝ `adsp_factory_dlkm.ko`-ից առաջ)։
   - Գործարկում է [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)-ը **յուրաքանչյուր փաթեթավորված `.ko`**-ի վրա՝ [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg)-ի նկատմամբ (սիմվոլներ + CRC-ներ՝ ճշգրիտ `modules.load` հերթականությամբ)՝ անմիջապես ձախողելով կառուցումը, եթե որևէ ոչ-KMI սիմվոլ ներթափանցի։
   - **`aosp`** ճյուղում փաթեթավորում է [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom)-ը `vendor_boot` ramdisk-ի մեջ (`ext4`/`f2fs`/`erofs`, առանց AVB)։
6. **Ուղղակի TWRP ZIP (`boot.img` + `vendor_boot.img` + `dtbo.img`).**
   - Օգտագործում է Rust-ով գրված `a52boot` գործիքը + `detzip.py`-ը՝ `out-aurora/`-ում դետերմինիստիկ TWRP ZIP և `SHA256SUMS` ստեղծելու համար։

---

## 6. Ճշգրիտ տարբերությունները `oneui`-ի և `aosp`-ի միջև (ընդամենը 11 ֆայլ)

| Ֆայլ | Ինչ է փոխվում `aosp` ճյուղում (ստուգված **Axion Android 16**-ի և **LineageOS 24**-ի վրա) |
| --- | --- |
| [`build.sh`](../build.sh) | Փոխում է լռելյայն `FLAVOR`-ը `oneui`-ից `aosp`-ի։ |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Ավելացնում են `fod_pressed` sysfs հանգույցը + `sysfs_notify()`-ը, որոնք ակնկալում է LineageOS/AOSP UDFPS սենսորը։ |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | Ուղարկում է `KEY_BLACK_UI_GESTURE` (`0x1c7`) **միայն** `SPONGE_EVENT_TYPE_SINGLE_TAP`-ի համար՝ վերացնելով կեղծ թրթռումները AOSP/Axion-ում ապակողպված վիճակում մատնահետքի գոտուն հպվելիս։ |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Զրոյացնում է `vdd->finger_mask`-ը և `finger_mask_bl_level`-ը `ss_panel_off_post()`-ում, որպեսզի HBM-ը երբեք չմնա կպած էկրանն անջատելիս։ |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Հեռացնում է `support_dex_mode;`-ը, որպեսզի AOSP-ում չգրանցվի `sec_touchpad` (`INPUT_PROP_POINTER`)՝ վերացնելով բեռնումից հետո կողպէկրանի մկնիկի ցուցիչը (պահվում է `oneui`-ում՝ DeX-ի համար)։ |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | Միացնում են 80 մվ WALT `input_boost` (`1152000` silver / `1228800` gold) և չեզոք `policy4`/`policy7` `walt/boost = 0` AOSP-ի վրա (One UI-ն փոխարենը օգտագործում է Samsung-ի Touch Booster-ը)։ |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | Փաթեթավորում են [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom)-ը և սահմանում `androidboot.verifiedbootstate=orange`, որպեսզի բեռնվի `/debug_ramdisk/adb_debug.prop`-ը (`ro.bpf.kver_override=6.12.97`)՝ ուղղելով `netd1shot-fail`-ը LineageOS 24-ում։ |

### Ընդհանուր բարելավումներ՝ ներդրված երկու ճյուղերում էլ (`oneui` և `aosp`)
- **Միասնական խիստ `android16-6.12` GKI KMI.** բոլոր վենդորային մոդուլներն անցնում են `check-kmi-modules.py` ստուգումը `gki/aarch64/abi.stg`-ի նկատմամբ՝ թույլ տալով անմիջապես օգտագործել երրորդ կողմի `AnyKernel3` GKI պատկերներ (Google GKI, WildKernels, KernelSU-Next, SUSFS) — ամբողջական մանրամասների համար տե՛ս Բաժին 13։
- **`exfat_aurora.ko`.** ծառից դուրս KMI-մաքուր exFAT դրայվեր՝ պանակների նախաընթերցմամբ + `blk_start_plug`, որը `first_stage_init`-ի ժամանակ փոխարինում է ներկառուցված չպատչավորված GKI `exfat`-ին, որպեսզի SD քարտի պանակների ցուցադրումը մնա արագ թե՛ One UI-ում, թե՛ AOSP-ում՝ նույնիսկ երրորդ կողմի GKI պատկերների դեպքում։
- **`/chosen/bootargs` → `/firmware/android` հայելավորում (`a52sxq_dsp_boot.ko`).** վերականգնում է `ro.boot.em.model`, `ro.boot.rp`, `ro.boot.bootloader` արժեքները և WPSS Wi-Fi firmware-ի ընտրությունը, երբ երրորդ կողմի GKI պատկերները կտրում են `/proc/cmdline`-ը `COMMAND_LINE_SIZE=2048`-ի վրա։
- **Մոդեմի SSR QRTR ioctl ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)).** իրականացնում է Samsung-ի `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) ioctl-ը՝ օգտագործելով KMI-ով արտահանված `rproc_report_crash(rproc, RPROC_FATAL_ERROR)`-ը `qcom,yupik-modem-pas`-ի վրա, ուղղելով `RADIO_UNAVAILABLE`-ը (բացակայող IMEI/baseband) One UI-ի առաջին բեռնման ժամանակ՝ Format Data / CSC նախակարգավորումից հետո։
- **5 ԳՀց Wi-Fi երկրի կոդի պահեստային անցում (`qcacld-3.0`).** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c)-ը և [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c)-ն չաջակցվող երկրի կոդերը (օրինակ՝ `SY`) վերահասցեավորում են `AE`-ի, որպեսզի 5 ԳՀց Wi-Fi-ը մնա միացված։
- **5 ԳՀց Wi-Fi + Մոբայլ Հոթսփոթ համատեղ աշխատանք (`qcacld-3.0`).** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c)-ն անտեսում է Samsung-ի vendor `skip_6g_and_indoor_freq_scan=1` INI կարգավորումը (`skip_6g_and_indoor_freq = false`), իսկ [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c)-ն պահպանում է պասիվ սկանավորման ժամանակը (110 մվ) non-DBS WCN6750-ում, որպեսզի 5 ԳՀց indoor/DFS ցանցերը մնան տեսանելի և օգտագործելի լրիվ արագությամբ՝ Հոթսփոթը (SoftAP) միացված ժամանակ։
- **Synaptics S3908 VBUS լիցքավորիչի աղմուկի ճնշում.** `support_vbus_notifier` + `SEC_INPUT_VBUS=1`-ը կապում է `DC_ENABLE_CHARGER_CONNECTED`-ը `sec_input_vbus_bind_ops()`-ի միջոցով՝ վերացնելով լիցքավորման ընթացքում կեղծ հպումները (`nlvl=255`)։
- **`CONFIG_THERMAL_STATISTICS=y`** `vendor/a73xq_gki.fragment`-ում (վիճակագրություն Thermal HAL-ի / `dumpsys thermalservice`-ի համար)։
- **Ստանդարտ ջերմային գոտիներ (`ap-therm`, `pa-therm`, `wf-therm`)**՝ գրանցված անմիջապես [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c)-ի ներսում (զրո DTS pinctrl կոնֆլիկտ, One UI sysfs-ը՝ անձեռնմխելի)։
- **VoIP `VOIP_MAX_Q_LEN`** [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c)-ում (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, յուրաքանչյուր զանգի համար դինամիկ հիշողության հատկացում)։
- **USB/MTP/ADB (`a52sxq_usb_glue`).** `dwc3-msm`-ը դինամիկ կերպով ստեղծում է `/sys/class/udc/a600000.dwc3`-ը մալուխը միացնելիս (`EXTCON_USB=true`). մալուխն անջատված վիճակում դատարկ `/sys/class/udc`-ն ակնկալվող վարքագիծ է։
- **KernelSU (LKM).** աշխատում է մաքուր և միանգամից, քանի որ `Image`-ը չփոփոխված GKI 6.12.97 է։

---

## 7. Ինչպես կառուցել զրոյից (տեղական միջավայրում կամ GitHub Actions-ում)

### Հոսթի նախապայմաններ (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Անհրաժեշտ գործիքաշարեր (toolchains)՝
- **AOSP Clang `clang-r536225`** *(պաշտոնական `android16-6.12` գործիքաշար՝ համապատասխան `build.config.constants`-ին)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`**՝ `aarch64-unknown-linux-musl` թիրախով + `rust-src`
- **`pahole >= 1.28`**

*(Ամենահեշտ ճանապարհը. fork արեք պահոցը և գործարկեք [`.github/workflows/build.yml`](../.github/workflows/build.yml)-ը GitHub Actions-ում — այն ավտոմատ կերպով ներբեռնում է բոլոր գործիքաշարերը, քեշավորում յուրաքանչյուր փուլ, կատարում խիստ KMI աուդիտ և հրապարակում TWRP ZIP ֆայլը **GitHub Releases**, **GitHub Actions Artifacts** և **Gofile** հարթակներում։)*

### Տեղական կառուցման հրամաններ
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Ամբողջական կառուցում + TWRP zip (AOSP կամ One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Մեկ փուլի արագ վերակառուցում + zip-ի վերափաթեթավորում (օրինակ՝ power, touch, audio):
./build.sh power zip
```

---

## 8. Սարքի վրա վրիպազերծման ստուգաթերթիկ (Termux + Root)

| Ախտանիշ | Termux հրաման (`su`) | Ինչ ստուգել |
| --- | --- | --- |
| **Դրայվերի խափանում / բեռնման խնդիր** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Փնտրեք `probe failed`, `-ENOENT` (բացակայող firmware), `Unknown symbol` կամ `Call trace`։ |
| **Մկնիկի ցուցիչ / տարօրինակ հպում** | `su -c 'getevent -lp'` | Փնտրեք `INPUT_PROP_POINTER`-ով սարքեր (օրինակ՝ `sec_touchpad`) կամ `REL_X`/`BTN_MOUSE`։ |
| **Մարտկոց / ջերմաստիճան** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Ստուգեք ջերմաստիճանները (`AP`, `PA`, `BAT`), `capacity`-ն և `status`-ը։ |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | Միացված USB-ի դեպքում պետք է ցուցադրի `a600000.dwc3` և `mtp,adb`։ |
| **3-րդ կողմի GKI bootargs / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | Ստուգեք, որ `exfat_aurora`-ն բեռնված է, և `/firmware/android`-ը հայելավորում է `em.model`, `rp` և `bootloader` արժեքները։ |
| **WALT touch boost կարգավորում** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Իրական ժամանակում փորձարկում է touch boost-ը՝ առանց վերակոմպիլյացիայի։ |
| **Տեսախցիկ / Սենսորներ / Աուդիո** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Հաստատեք 6 տեսախցիկները (`0..4, 54`), 33 սենսորները + UDFPS և `lahaina-yupikidp-snd-card`-ը։ |

Այս ամբողջական քարտեզով (**QCM6490/ACK հիմք → նվազագույն միջուկի պատչեր → 14-փուլանոց `build.sh` → DTS + 5.4→6.12 կամուրջներ → One UI ընդդեմ AOSP → սարքի վրա վրիպազերծում**), այժմ ավելի խորը դիտարկենք **ցածր մակարդակի ինժեներական մեխանիզմները**, որպեսզի իսկապես տիրապետեք Linux 6.12-ի գործարկման յուրաքանչյուր շերտին։

---

## 9. Galaxy A73 5G-ի բեռնման անատոմիա (ABL → Linux 6.12 → Android)

Հասկանալը, թե **ինչ է տեղի ունենում Power կոճակը սեղմելուց հետո առաջին մի քանի վայրկյանում**, այն է, ինչը տարբերում է ենթադրությունները իրական միջուկային ինժեներիայից.

```mermaid
flowchart TD
    A["1. Samsung ABL (Բեռնիչ / Bootloader)"] --> B["Կարդում է boot.img (Image + PROCA magic 0x28 շեղման վրա)"]
    A --> C["Կարդում է vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Կարդում է dtbo.img (a73xq-realboot-dtbo.dtbo՝ ըստ board-id-ի)"]
    B --> E["2. ABL-ը կիրառում է DTBO-ն DTB-ի վրա (libufdt) և միացնում cmdline-ները"]
    C --> E
    D --> E
    E --> F["3. Անցնում է Linux 6.12 Image-ին (մաքուր GKI կամ 3-րդ կողմի AnyKernel3)"]
    F --> G["4. Առաջին փուլի Init (բեռնում է ramdisk մոդուլները, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot-ը հայելավորում է /chosen/bootargs -> /firmware/android; միացնում է /data (ICE raw բանալիներ)"]
    H --> I["6. Երկրորդ փուլի Init (բեռնում է techpack/*.ko + կարդում ro.boot.*-ը DT-ից)"]
    I --> J["7. Android HAL-ներ, SurfaceFlinger, Zygote -> Հիմնական էկրան"]
```

### 5 «գաղտնիքները», առանց որոնց 5.4 Samsung սարքը չի բեռնի Linux 6.12
Սրանք կարգավորված են [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh)-ում և ramdisk-ի ներսի `modules.options`-ում.

| Կարգավորում | Տեղադրություն | Ինչու է պարտադիր |
| --- | --- | --- |
| **PROCA Magic (`0xecefecef`՝ `0x28` շեղման վրա)** | Հում `Image` վերնագիր (`PROCA_MAGIC=1`) | Samsung-ի ABL-ը ստուգում է այս 4 բայթը ARM64 միջուկի վերնագրում. առանց դրանց այն կարող է մերժել կամ ձախողել բեռնումը։ |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | 5.4 դարաշրջանի TrustZone (TZ) ծրագրակազմը չի իրականացնում 6.12 SHM Bridge-ը. այն միացված թողնելն առաջացնում է TZ SCM խափանումներ/panic-ներ։ |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **Կրիտիկական է `/data`-ի համար։** 5.4 ծրագրակազմն ակնկալում է հում ICE (Inline Crypto Engine) բանալիներ՝ 6.12 HWKM-ի փոխարեն։ Առանց սրա `/data`-ն չի վերծանվում/չի միանում։ |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Հետաձգում է աուդիո/ADSP դրայվերների նախնականացումը (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) մինչև ADSP-ի բեռնման ավարտը՝ կանխելով բեռնման մրցավազքի (race condition) խնդիրները։ |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Կարգավորում է Adreno 642L GPU-ի հաճախականության բարձրացման շեմը։ |

### Ինչպես է `first-stage.py`-ը կառուցում Ramdisk մոդուլների հերթականությունը
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py)-ը ավտոմատ կերպով որոշում է, թե որ `.ko` մոդուլները պետք է գտնվեն `vendor_boot` ramdisk-ում՝
1. Սկսում է Qualcomm-ի պաշտոնական Lahaina ցանկից (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`)։
2. Հեռացնում է միայն Snapdragon 888-ին հատուկ մոդուլները (`SM8350_ONLY`. `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko` և այլն)։
3. Ավելացնում է USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`), PMIC կոճակներ/GPIO-ներ (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`) և `exfat_aurora.ko` (դասավորված `sdfat.ko`-ից առաջ)։
4. Ռեկուրսիվորեն անցնում է `modules.dep`-ով, որպեսզի `modules.load`-ը **միշտ բեռնի կախվածությունները դրանց սպառողներից առաջ**։

---

## 10. Գործնական C օրինակներ. 5.4 դրայվերի ձեռքով տեղափոխում Linux 6.12

Իրական **առաջ (Linux 5.4)** և **հետո (Linux 6.12)** օրինաչափություններ, որոնց անընդհատ կհանդիպեք Samsung/Qualcomm դրայվերները տեղափոխելիս՝

### 1) `remove()` ֆունկցիան վերադարձնում է `void`
```c
/* ԱՌԱՋ (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* ՀԵՏՈ (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` առանց երկրորդ պարամետրի
```c
/* ԱՌԱՋ (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* ՀԵՏՈ (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` և `strscpy()`
```c
/* ԱՌԱՋ (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* ՀԵՏՈ (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) Առանց շեմի ջերմային գոտու գրանցում (իրական օրինակ [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c)-ից)
```c
static int sec_therm_tz_get_temp(struct thermal_zone_device *tzd, int *temp)
{
    struct sec_therm_info *info = thermal_zone_device_priv(tzd);
    int adc = sec_therm_get_adc_data(info);
    if (adc < 0)
        return adc;
    *temp = convert_adc_to_temper(info, adc) * 100; /* 0.1°C -> մ°C */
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

### 5) `Unknown symbol` սխալի ուղղում ծառից դուրս մոդուլներում (`KBUILD_EXTRA_SYMBOLS`)
Ամեն անգամ, երբ `techpack/samsung/power/`-ի որևէ մոդուլ կանչում է `sec_core.ko`-ի կամ `qcom-soc`-ի արտահանած սիմվոլ, `modpost`-ին անհրաժեշտ են այդ սիմվոլների CRC-ները։ Այդ պատճառով [`build.sh`](../build.sh)-ը փոխանցում է՝
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Խորհուրդ.** Եթե մոդուլը չի բեռնվում `dmesg`-ում `Unknown symbol foo (err -2)` սխալով, ստուգեք երեք բան՝ (1) տրամադրող մոդուլը `modules.load`-ում նշված է **ավելի շուտ**, (2) `foo`-ն արտահանված է `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL`-ով նույն `Module.symvers` կառուցումից, և (3) եթե թիրախավորում եք երրորդ կողմի GKI պատկերներ, `foo`-ն առկա է [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg)-ում՝ համընկնող CRC-ով։

---

## 11. Ինչպես կարդալ Kernel Panic-ը և գտնել ճշգրիտ C տողը

Երբ միջուկը վթարվում է, և `dmesg`-ը կամ `/sys/fs/pstore/console-ramoops-0`-ն ցուցադրում է՝
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Գտեք **ճշգրիտ C ֆայլը և տողի համարը**՝ օգտագործելով **չմաքրված (unstripped)** բինար ֆայլը (վրիպազերծման սիմվոլներով).
```bash
# Հիմնական միջուկի (vmlinux) ներսում վթարի դեպքում:
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# .ko մոդուլի ներսում վթարի դեպքում (օգտագործեք չմաքրված .ko-ն, ՈՉ թե out/modules-ում գտնվող մաքրված տարբերակը):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### `dmesg`-ի ամենահաճախ հանդիպող սխալների կոդերի վերծանումը.
- **`-ENOENT (-2)`.** բացակայող firmware ֆայլ (ստուգեք `firmware_class.path`-ը cmdline-ում և `/vendor/firmware*`-ը) կամ բացակայող միջուկի սիմվոլ (`Unknown symbol`)։
- **`-ENOTTY (-25)`.** չաջակցվող ioctl (օրինակ՝ ինչու Samsung RILD-ին պետք էր `IPC_SUB_IOCTL_SUBSYS_GET_RESTART`-ը `af_qrtr.c`-ում)։
- **`-ENODEV (-19)` / `-EINVAL (-22)`.** բացակայող DTS հատկություն կամ թույլատրելի սահմաններից դուրս արժեք։
- **`-EBUSY (-16)`.** ռեսուրսների կոնֆլիկտ (օրինակ՝ երկու դրայվեր փորձում են օգտագործել նույն GPIO/pinctrl-ը, կամ UDC-ն զբաղված է)։
- **`-EPROBE_DEFER (-517)`.** դրայվերը սպասում է մեկ այլ տրամադրողի (ժամացույց, կարգավորիչ, IIO, շինա). եթե այն մնում է ընդմիշտ հետաձգված, ստուգեք `cat /sys/kernel/debug/devices_deferred`։

---

## 12. Երկարաժամկետ սպասարկում. Aurora Kernel-ի կենսունակության պահպանում

### Նոր Kconfig պարամետրի անվտանգ ավելացում
1. Հիմնական GKI պարամետրերի համար (օրինակ՝ `CONFIG_THERMAL_STATISTICS=y`), ավելացրեք դրանք [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment)-ում։
2. SM7325 SoC մոդուլների պարամետրերի համար ավելացրեք դրանք [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment)-ում։
3. Նախքան կառուցելը փորձնական ստուգեք կոնֆիգուրացիայի միաձուլումը.
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. GitHub Actions-ում `arch/arm64/configs/`-ի տակ ցանկացած փոփոխություն ավտոմատ կերպով թարմացնում է `aurora-base` քեշի բանալին և գործարկում մաքուր GKI վերակառուցում։

### `oneui`-ի և `aosp`-ի համաժամեցումն առանց ջանքի
- Կատարեք ընդհանուր միջուկի/դրայվերների ուղղումները **`oneui`** ճյուղում՝ որպես մաքուր, կենտրոնացված commit-ներ։
- Տեղափոխեք դրանք **`aosp`** ճյուղ՝ `git cherry-pick <hash>`-ի միջոցով (ճյուղերի միջև պետք է տարբերվեն միայն Բաժին 6-ի 11 ֆայլերը)։
- Միայն փաստաթղթավորմանը վերաբերող commit-ների (`README.md`, `docs/`) վերնագրում ներառեք `[skip ci]`, որպեսզի CI-ն ավելորդ կառուցման րոպեներ չծախսի։

---

## 13. Խիստ `android16-6.12` GKI KMI ինժեներիա (3-րդ կողմի AnyKernel3 աջակցություն)

Սկսած **Aurora Kernel v1.9**-ից՝ թե՛ **`oneui`**, թե՛ **`aosp`** ճյուղերն ունեն միասնական **100% խիստ `android16-6.12` KMI համատեղելիություն** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`)։ Սա նշանակում է, որ `vendor_boot.img`-ի ներսում գտնվող յուրաքանչյուր վենդորային `.ko` ներմուծում է միայն Google-ի սառեցված `android16-6.12` ABI-ի արտահանած սիմվոլները՝ թույլ տալով օգտատերերին ուղղակիորեն `boot.img`-ի վրա տեղադրել պաշտոնական Google GKI, **WildKernels**, **KernelSU-Next** կամ **SUSFS** `AnyKernel3.zip` / `Image` կառուցումներ՝ առանց `Unknown symbol` սխալների։

### Ինչպես Aurora-ն հասավ 100% KMI մաքրության (առանց ֆունկցիոնալ կորուստների)

1. **Գործիքաշարի և CRC համապատասխանեցում.**
   - Օգտագործում է պաշտոնական `android16-6.12` **`clang-r536225`**, փոխանցում է **`KBUILD_GENDWARFKSYMS_STABLE=1`** և **`-D__ANDROID_COMMON_KERNEL__`**, և ստուգում `Module.symvers` CRC-ները [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py)-ի միջոցով։
   - Անջատում է `CONFIG_RUST_INLINE_HELPERS`-ը `a73xq_gki.fragment`-ում, որպեսզի `rustup` Rust 1.82.0-ն (LLVM 19.1.1) ուղղակիորեն արտադրի `.o` ֆայլեր՝ LLVM 19.1.1 bitcode-ը LLVM 19.0.1 `clang-r536225`-ին փոխանցելու փոխարեն (ինչը նախկինում սխալ էր կոմպիլացնում `__ashmem_init`-ը՝ առաջացնելով boot panic 0.43 վայրկյանում)։

2. **Հեռացվել են բոլոր `__symbol_get()` / `__symbol_put()` կանչերը `techpack/`-ում.**
   - `__symbol_get` / `__symbol_put`-ը հեռացված են խիստ GKI միջուկներում։ Aurora-ն փոխարինել է միջմոդուլային յուրաքանչյուր կապ ուղղակի գրանցմամբ (push registration) կամ arm64-անվտանգ թույլ տվյալների նախնականացման ցուցիչներով (`R_AARCH64_ABS64`).
     - `msm_drm` ↔ `dev_ril_bridge`. `msm_drm`-ն արտահանում է `ss_a52_drb_set_registrar()`, իսկ `dev_ril_bridge_init()`-ը փոխանցում է `register_dev_ril_bridge_event_notifier`-ը։
     - `sec_common_fn` ↔ `vbus_notifier`. `sec_common_fn`-ն արտահանում է `sec_input_vbus_bind_ops()`, իսկ `vbus_notifier_init()`-ը փոխանցում է VBUS ծանուցիչի ops-ը (պահպանելով լիցքավորիչի աղմուկի ճնշման ռեժիմը)։
     - `adsp_factory_dlkm` ↔ `sec_vibrator`. բեռնում է `sec_vibrator.ko` + `dc_vibrator.ko` մոդուլներն անմիջապես `adsp_factory_dlkm.ko`-ից առաջ՝ ուղիղ կապի համար։
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`. կապում է `sched_set_boost()`-ը թույլ `R_AARCH64_ABS64` ցուցիչով (`sched-walt.ko`-ն բեռնվում է ավելի վաղ՝ առաջին փուլի մոդուլներում)։

3. **Փոխարինվել են մնացած բոլոր 15 ոչ-KMI սիմվոլները 7 մոդուլներում.**
   - `msm_kgsl.ko`. մուտք է գործում devfreq `governor`/`available_governors`-ին KMI-ով արտահանված `kernfs_find_and_get()` + `sysfs_ops`-ի միջոցով՝ `filp_open`/`kernel_read`/`kernel_write`-ի փոխարեն։
   - `adsp_factory_dlkm.ko`. իրականացնում է `filp_open`/`vfs_read`/`vfs_write`-ը `compat612.h`-ում՝ KMI-ով արտահանված `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec`-ի միջոցով (`MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` ներմուծմամբ)։
   - `a52sxq_bwcompat.ko`, `a52sxq_dsp_boot.ko`, `a52sxq_vrr_state.ko`. ներդնում են (inline) `kernfs_get()`-ը և `kobject_get_unless_zero()`-ն, փոխարինում `device_reprobe()`-ը KMI-ով արտահանված `device_release_driver()` + `device_attach()`-ով։
   - `sdfat.ko`. ներդնում է `vfs_parse_fs_param_source()`-ը և կառուցում թիրախային `fs_context`-ը `put_fs_context()` / `module_put()` + `init_fs_context`-ի միջոցով։
   - `platform_dlkm.ko`. ներդնում է `snd_power_wait()`-ը՝ օգտագործելով `snd_power_ref`/`unref`/`get_state`։

4. **Bootargs հայելավորում 2048-բայթանոց 3-րդ կողմի GKI պատկերների համար ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)).**
   - Samsung ABL-ը DTB/վենդորային cmdline-ներից հետո ավելացնում է ~2.6 ԿիԲ `androidboot.*` պարամետր (ընդհանուր ~3.6 ԿիԲ)։ Ստանդարտ երրորդ կողմի GKI պատկերներն օգտագործում են `COMMAND_LINE_SIZE=2048` և կտրում են `/proc/cmdline`-ը՝ կորցնելով `ro.boot.em.model`, `ro.boot.rp` (անհրաժեշտ է `wifi_firmware.rc`-ին WPSS Wi-Fi firmware-ի համար) և `ro.boot.bootloader` (ինչի պատճառով `sm7325-common` libinit-ը հետ է ընկնում A52s-ի վրա)։
   - `a52sxq_dsp_boot.ko`-ն `first_stage_init`-ի ժամանակ կարդում է չկտրված կենդանի Device Tree `/chosen/bootargs`-ը և հայելավորում յուրաքանչյուր `androidboot.<key>=<val>` արժեք `/firmware/android/<key>`-ի մեջ՝ օգտագործելով KMI-ով արտահանված OF API-ները (`of_chosen`, `of_find_node_opts_by_path`, `of_get_property`, `of_get_child_by_name`, `of_add_property`), որպեսզի երկրորդ փուլի `init`-ը մաքուր կերպով լրացնի բոլոր `ro.boot.*` հատկությունները։

5. **Ծառից դուրս KMI-մաքուր exFAT (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)).**
   - Փաթեթավորում է Aurora-ի պատչավորված `fs/exfat`-ը (`exfat_dir_readahead` + `blk_start_plug`) որպես KMI-մաքուր վենդորային մոդուլ, որը `first_stage_init`-ում բեռնվում է `sdfat.ko`-ից առաջ։
   - `module_init()`-ի ժամանակ այն ապագրանցում է ներկառուցված չպատչավորված GKI `exfat` ֆայլային համակարգը և գրանցում իրեն որպես `exfat` (օգտագործելով առանձին SLUB քեշի անուններ՝ բախումներից խուսափելու համար)՝ երաշխավորելով SD քարտի պանակների արագ դիտում նույնիսկ երրորդ կողմի AnyKernel3 GKI պատկերների վրա։

6. **Ավտոմատացված CI և փաթեթավորման աուդիտ ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)).**
   - Գործարկվում է ավտոմատ կերպով `package-zip.sh`-ում և GitHub Actions-ում՝ ստուգելով յուրաքանչյուր փաթեթավորված `.ko` ճշգրիտ `modules.load` հերթականությամբ՝ [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg)-ի նկատմամբ։

### 3-րդ կողմի AnyKernel3 GKI համատեղելիության մատրիցա
| Թիրախ | Կարգավիճակ | Նշումներ |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **Կայուն** | Ստուգված է 3-րդ կողմի `android16-6.12` GKI պատկերներով (օրինակ՝ `android16-6.12 KMI 7`՝ AnyKernel3-ի միջոցով)։ |
| **`oneui` (One UI 9)** | **Ստուգված** | Աշխատում է թե՛ Aurora-ի `boot.img`-ով, թե՛ 3-րդ կողմի `android16-6.12` AnyKernel3 GKI պատկերներով։ |
| **`oneui` (One UI 8)** | **Պահեք Aurora `boot.img`-ը** | Aurora-ի սեփական `oneui` կառուցումն աշխատում է մաքուր One UI 8-ի վրա, մինչդեռ 3-րդ կողմի AnyKernel3 GKI պատկերները կանգ են առնում բեռնման անիմացիայի վրա One UI 8-ում։ |
| **Չսառեցված LTS / Այլ հիմնական տարբերակներ** | **Չաջակցվող** | Չսառեցված LTS կառուցումները (օրինակ՝ `6.12.117 LTS`) կամ այլ հիմնական տարբերակները (օրինակ՝ `6.18-android17`) կոտրում են `module_layout` / KMI սիմվոլների CRC-ները `first_stage_init`-ի ընթացքում։ |

Այս ամբողջական ինժեներական ձեռնարկով յուրաքանչյուրը կարող է ամբողջովին ինքնուրույն հասկանալ, վրիպազերծել և զարգացնել Linux 6.12-ը Galaxy A73 5G-ի վրա։

---

## 14. Ինչպես են Samsung One UI-ն (8 և 9) և կենսաչափությունը կայուն աշխատում Linux 6.12 GKI-ի վրա

Միջուկի մշակողների շրջանում հաճախ տրվող հարց է. *«Ինչպե՞ս են Samsung One UI-ն, Knox/համակարգային ծառայությունները և մատնահետքի օպտիկական սենսորը կայուն աշխատում Linux 6.12-ի վրա, երբ սարքը գործարանից թողարկվել է Linux 5.4-ով և փակ vendor blob-ներով»:*

### 1. Բաց GPL Samsung դրայվերներ ընդդեմ փակ Userspace HAL-երի
- **Samsung-ի միջուկի դրայվերները փակ չեն.** GPLv2 արտոնագրով Samsung-ը հրապարակում է բոլոր միջուկային դրայվերների C կոդը (`opensource.samsung.com`): Aurora-ում նախապես կոմպիլացված `.ko` ֆայլեր չկան. բոլոր դրայվերները (`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`) տեղափոխվել են C-ով 5.4-ից դեպի Linux 6.12 API-ներ և հավաքվել `vendor_boot.img`-ում:
- **Ինչու են փակ HAL-երը շարունակում աշխատել.** `/vendor/lib64/*` HAL-երն աշխատում են **userspace**-ում, firmware-ները՝ համապրոցեսորների վրա, իսկ Trusted App-երը՝ **TrustZone**-ում: Դրանք միջուկի հետ շփվում են բացառապես **`/sys`, `/dev` և `ioctl` ABI-ներով**, որոնք Aurora-ն պահպանում է 5.4-ի հետ լիովին նույնական:

### 2. One UI համատեղելիության մոդուլներ (`techpack/samsung/oneui/`)
Բեռնվում են `first_stage_init`-ի ընթացքում (`aosp`-ում `ONEUI_ONLY` մոդուլները բաց են թողնվում).
- **`freecess.ko`** (One UI գործընթացների սառեցում), **`sdp_dek.ko`** (Knox SDP `vold`-ի համար), **`sec_argos.ko`**, **`input_booster.ko`**, **`cpufreq_limit.ko`** (+ SSRM/HyPer `gpu_max_clock` մոտակա հաճախականության համապատասխանեցում), **`a52sxq_vrr_state.ko`** (120 Հց VRR), **`sec-battery.ko`** (`s2mu106` + `sm5451`), **`ufs_sec_sysfs.ko`**, **`blk_sec_stats.ko`**, **`exfat_aurora.ko` / `sdfat.ko`** և **`hid-samsung.ko`**:

### 3. Օպտիկական մատնահետք և 5.4 TrustZone կամուրջ
Չորս շերտ աշխատում է միաժամանակ՝ առանց գործարանային TZ firmware-ը փոփոխելու.
1. **TZ / TEE կամուրջ (`techpack/secure/`).** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`** (ION → 6.12 DMA-BUF կամուրջ) + `qcom_scm a52_no_shm_bridge=1`:
2. **Սենսոր և Samsung Sysfs.** `fingerprint.ko` (Goodix GW9558X) + `fingerprint_sysfs.ko` (`/sys/class/fingerprint/*`):
3. **Էկրանի HBM (`techpack/display/`).** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` բոլոր 4 AMOLED վահանակների համար:
4. **UFS Inline գաղտնագրում (`ICE_RAW=1`).** `qcom_ice a52_no_hwkm=1` և `ufshcd_crypto_qti a52_raw_keys=1` FBE `/data`-ի համար:

### 4. Samsung բեռնիչի, RIL-ի և հիշողության առանձնահատկություններ
- **`COMMAND_LINE_SIZE=4096`** + `/chosen/bootargs` → `/firmware/android` հայելավորում (`a52sxq_dsp_boot.ko`), **PROCA magic (`0xecefecef`)**, QRTR **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`** (առաջին միացման IMEI ուղղում) և **Linux 6.12 Multi-zRAM + Writeback** (`zsmalloc.ko` + `zram.ko`):

---

## 15. Հեղինակներ և շնորհակալություններ (`a52s` / `a52sxq` և SM7325 հիմք)

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G (`a52sxq`) Linux 6.12 բերման (bring-up) հիմքը և բոլոր `a52*` / `a52sxq*` բաղադրիչները։
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP միջուկ և UDFPS/HBM ադապտացիաներ։
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 տեղեկատու հիմք։
- [**@utkustnr**](https://github.com/utkustnr) — MCK տեղեկատու հիմք։
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA։
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel-ի Galaxy A73 5G (`a73xq`) պորտավորում, խիստ GKI KMI ինժեներիա և սպասարկում։
