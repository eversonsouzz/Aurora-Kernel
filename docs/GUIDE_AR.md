# الدليل الشامل: كيفية جلب وفهم وبناء نواة Linux 6.12 لجهاز Galaxy A73 5G (`a73xq` — Aurora Kernel)

يجمع هذا الدليل **كافة التفاصيل التقنية** حول كيفية جلب وتقوية وبناء نواة **Aurora Kernel v2.1 (Linux 6.12.97)** لتوافق صارم مع GKI KMI لهاتف **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — لكل من **One UI (One UI 8 و 9)** و **AOSP / LineageOS** (تم التحقق منها على **Axion Android 16** و **LineageOS 24 / Android 17**).

كُتب هذا الدليل لكي يتمكن **أي شخص** من التعلّم وإعادة البناء والتعديل وتشخيص الأعطال **خطوة بخطوة وبشكل مستقل**.

---

## 1. كيف يعمل هاتف صدر عام 2022 بنواة Linux 5.4 على نواة Linux 6.12؟

يعتمد هاتف Galaxy A73 5G على معالج **Qualcomm Snapdragon 778G (`SM7325` / الاسم الرمزي `yupik`)** الذي صدر رسميًا بنواة **Linux 5.4**. نقل هاتف مباشرة من 5.4 إلى 6.12 من الصفر يكاد يكون مستحيلًا عادةً، لكن ما جعل ذلك ممكنًا في معالج SM7325 هو وجود شريحة IoT شقيقة له:

- تُنتج كوالكوم شريحة صناعية/IoT باسم **QCM6490 (`yupik-iot` / `katmai`)**، وهي تشترك عمليًا في **نفس السيليكون** الموجود في Snapdragon 778G (`SM7325`).
- ونظرًا لأن شريحة QCM6490 تحظى بدعم IoT طويل الأمد، واصلت كوالكوم (**CodeLinaro / CLO**) صيانة تعريفات المعالج رسميًا حتى **Linux 6.12**.
- تجمع نواة Aurora Kernel بين **3 ركائز**:
  1. **نواة GKI الأساسية:** نواة أندرويد المشتركة من جوجل (**ACK `android16-6.12-2026-12_r7`**, إصدار `Linux 6.12.81`)، متوافقة تمامًا مع واجهة `android16-6.12` KMI الصارمة (`gki/aarch64/abi.stg`).
  2. **تعريفات المعالج (`SM7325` / `QCM6490`):** شجرة `techpack/qcom-soc/` + أشجار كوالكوم `techpack/` (معالج الرسوميات Adreno 642L، الشاشة MSM DRM، الكاميرا Spectra، الصوت Bolero/Q6، الفيديو Venus، الواي فاي والبلوتوث WCN6750، المودم DataIPA/RMNET، و SecureMSM).
  3. **تعريفات اللوحة الخاصة بهاتف Galaxy A73 5G (`techpack/samsung/` + DTS):** شرائح S2MU106 + SM5451 (الشاحن/مقياس الوقود/MUIC/USB-PD/مؤشرات LED)، شاشة اللمس Synaptics S3908 (مع وضع رفض ضوضاء الشاحن عبر VBUS)، جميع شاشات AMOLED الأربع الخاصة بـ A73، بصمة الشاشة البصرية Goodix GW9558X، مضخمات الصوت الستيريو Cirrus Logic CS35L41، شريحة NFC من نوع NXP PN547، محرك الاهتزاز، حساسات ADSP، ووحدة `exfat_aurora.ko`.

> [!NOTE]
> **لماذا لا يحتوي المستودع على 1.3 مليون التزام (commit) من تاريخ Linux؟**
> يتجاوز تاريخ Git الكامل لنواة Linux + ACK 6.12 حجم **4 جيجابايت**، ويصطدم بحدود الرفع والحزم في GitHub، ويبطئ الاستنساخ على Termux و CI. لذلك تبدأ Aurora من **4 التزامات أساسية نظيفة مرتبة حسب الطبقات** (`ACK 6.12.81` ← `qcom-soc` ← تعريفات كوالكوم `techpack/*` ← تعريفات وملفات DTS الخاصة بـ A73 + `build.sh` + CI)، وكل تعديل فوقها يمتلك تاريخ التزامات عاديًا لكل تغيير.

---

## 2. خارطة الطريق الكاملة: كيفية جلب نواة Linux 6.12 من الصفر (7 مراحل)

إذا أردت أن تتعلم كيفية **جلب نواة Linux 6.12 على جهاز كوالكوم/سامسونج بنواة 5.4 منذ اليوم الأول**، فاتبع هذه المراحل الهندسية السبع الفعلية:

### المرحلة 1 — إيجاد قاعدة Linux 6.12 للمعالج (SoC)
- تحقق مما إذا كان معالجك (أو شريحة IoT شقيقة له) يمتلك دعمًا رسميًا لـ Linux 6.12 على Qualcomm CLO (بالنسبة لـ SM7325: **QCM6490 / `yupik-iot`**).
- اجمع نواة **Google ACK `android16-6.12`**، وشجرة **CLO `qcom-soc` 6.12**، وملف إعدادات المورّد الخاص بها (`lahaina_perf.fragment`).

### المرحلة 2 — تطبيق أقل قدر ممكن من رقع ACK الأساسية (للحفاظ على نظافة GKI!)
في Aurora Kernel تبقى نواة ACK الأساسية شبه غير معدّلة تمامًا للحفاظ على التوافق الصارم مع `android16-6.12` GKI (ولهذا السبب تعمل **KernelSU LKM** وصور GKI الخارجية عبر `AnyKernel3` فورًا دون أي رقع داخل الشجرة!). يوجد تعديلان أساسيان فقط في صورة `Image` الخاصة بـ Aurora:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): ضبط `COMMAND_LINE_SIZE` على **`4096`** — لأن محمّل الإقلاع في سامسونج (ABL) يضيف نحو 3.2 كيلوبايت من وسائط الإقلاع؛ والقيمة الافتراضية `2048` في Linux تقتطعها. *(وبالنسبة لصور GKI الخارجية ذات حد 2048 بايت، تقوم وحدة `a52sxq_dsp_boot.ko` أيضًا بنسخ `/chosen/bootargs` غير المقتطعة إلى `/firmware/android` — راجع القسم 13.)*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): تحسين القراءة الاستباقية لمجلدات exFAT مع `blk_start_plug` لتسريع استعراض مجلدات بطاقة SD على تخزين أندرويد/سامسونج. *(وبالنسبة لصور GKI الخارجية غير المرقعّة، توفّر Aurora أيضًا وحدة خارجية نظيفة لـ KMI باسم **`exfat_aurora.ko`** — راجع القسم 13.)*

### المرحلة 3 — بناء نواة GKI نظيفة (`out/gki`) + تجهيز `qcom-soc` (`out/lahaina`)
- جهّز سلسلة الأدوات المطابقة تمامًا لـ `android16-6.12` (**`AOSP Clang r536225`**، و `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`، و `bindgen 0.69.5`، و `pahole >= 1.28`).
- ابنِ `Image` + `Module.symvers` في `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`) مع **`KBUILD_GENDWARFKSYMS_STABLE=1`** و **`-D__ANDROID_COMMON_KERNEL__`**، وعطّل `CONFIG_RUST_INLINE_HELPERS` (لمنع تعارض bitcode من `rustc` المبني على LLVM 19.1.1 مع `clang` المبني على LLVM 19.0.1 والذي يسبب خطأ ترجمة في `__ashmem_init`).
- نفّذ **تجهيز `qcom-soc`** (`ensure_soc_staging()` في `build.sh`): يجهّز `drivers/` و `net/` والملفات الواردة في `techpack/qcom-soc/common_sources.bzl` داخل `out/soc-repo-staging`، ويدمج فوقها `techpack/qcom-soc/`، ويطبّق **3 فروقات توافق**:
  - `drivers/regulator/fixed.c` + `fixed.diff` ← `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` ← `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` ← `virtio_net.c`
- هيّئ `out/lahaina` باستخدام `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`، وابنِ وحدات معالج SM7325، وابنِ ملف `yupik.dtb` مع الرموز (`DTC_FLAGS=-@`).

### المرحلة 4 — تجميع شجرة العتاد (DTB + DTBO) وجسور البرامج الثابتة 5.4 ← 6.12
- استخرج ملفات DTB/DTBO الأصلية من الهاتف ونظّم عُقد اللوحة حسب الأنظمة الفرعية تحت `arch/arm64/boot/dts/samsung/a73xq/`.
- تحقق دائمًا من التراكبات (overlays) عبر `fdtoverlay` و `ufdt-host/check.sh` (يحاكي فحص محمّل الإقلاع Samsung ABL **قبل** التفليش).
- طبّق إصلاحات جسور البرامج الثابتة من جيل 5.4 (مفصّلة في القسم 5 والقسم 9).

### المرحلة 5 — الإقلاع الأول (First-Stage Mount + وحدة الطرفية)
- **القاعدة الذهبية في الجلب:** لا تحاول أبدًا تشغيل الكاميرا والصوت والواي فاي في اليوم الأول!
- ضع في ramdisk المرحلة الأولى (`vendor_boot`) الحد الأدنى فقط من الوحدات اللازمة لربط تخزين UFS (`/system`، `/vendor`، `/data`) والوصول إلى ADB: الساعات (`clk_qcom`, `gcc_sc7280`)، منظمات الجهد، RPMh، pinctrl، IOMMU، UFS (`ufs_qcom`)، `qcom-qmp-phy`، `dwc3-msm`، و PON/watchdog.
- إذا حدث انهيار (panic) قبل ADB، اسحب `/sys/fs/pstore` أو `sec_log` من TWRP.

### المرحلة 6 — نقل تعريفات اللوحة (`techpack/`) نظامًا فرعيًا تلو الآخر
بمجرد أن يقلع الهاتف ويتوفر لديك `dmesg` + `logcat`، شغّل الأنظمة الفرعية بهذا الترتيب:
1. **الشاشة + اللمس** (خرج مرئي + تفاعل + وضع رفض ضوضاء الشاحن عبر VBUS).
2. **الطاقة / البطارية / USB** (S2MU106 + SM5451 + `sec-battery` + جسر `a52sxq_usb_glue` extcon ← `dwc3-msm`).
3. **الرسوميات (`msm_kgsl`) + الفيديو (`msm-vidc` مع `.mdt`) + الصوت (Bolero + Cirrus CS35L41)**.
4. **الواي فاي / البلوتوث (`qcacld-3.0`, `icnss2`) + المودم (`dataipa`, `datarmnet`, `dev_ril_bridge`, و QRTR SSR ioctl)**.
5. **الكاميرا (Spectra 6.12) + البصمة البصرية (Goodix GW9558X) + NFC (PN547) + الحساسات (ADSP)**.

> [!TIP]
> **أشهر تغييرات واجهات تعريفات Linux من 5.4 إلى 6.12 التي ستواجهها أثناء النقل:**
> - أصبحت `platform_driver.remove` و `i2c_driver.remove` تُرجع `void` (وليس `int`).
> - أصبحت `i2c_driver.probe` تأخذ معاملًا واحدًا فقط `(struct i2c_client *)` (بدون `const struct i2c_device_id *`).
> - لم تعد `class_create("name")` تأخذ `THIS_MODULE`.
> - أُزيلت `strlcpy()` ← استبدلها بـ `strscpy()`.
> - دوال `of_get_named_gpio` القديمة ← انتقل إلى `gpiod` أو الدوال المساعدة المحدّثة.
> - مناطق الحرارة بدون نقاط عتبة (tripless) ← `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.
> - يجب أن تتجنب وحدات GKI KMI الصارمة استدعاء `__symbol_get()`/`__symbol_put()`، وأن تستورد `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` عند الحاجة (راجع القسم 13).

### المرحلة 7 — مواءمة الرومات، تدقيق KMI الصارم، سكربت بناء موحّد و CI
- أبقِ الفروق بين One UI و AOSP في أضيق نطاق وبتركيز عالٍ (11 ملفًا فقط بين الفرعين!).
- دقّق كل وحدة `.ko` مغلّفة تلقائيًا مقابل `gki/aarch64/abi.stg` عبر `scripts/aurora/check-kmi-modules.py`.
- اجمع كل المراحل في سكربت `build.sh` واحد قابل لإعادة الإنتاج، واربط GitHub Actions (`.github/workflows/build.yml`) مع التخزين المؤقت لكل مرحلة والنشر التلقائي إلى **GitHub Releases** و **GitHub Actions Artifacts** و **Gofile**.

---

## 3. معمارية GKI 2.0 وخريطة المراحل الـ 14 الكاملة في `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 out-of-tree techpack/ module stages (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + check-kmi-modules.py + ramdisk + TWRP ZIP)"]
```

### ملفات الإعدادات (لماذا لا يوجد `a73xq_defconfig` واحد متكامل؟)
| الملف | الوظيفة |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | قاعدة Google GKI الأصلية (تُترك دون تعديل). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | تعديلات Aurora على GKI (`CONFIG_LOCALVERSION="-Aurora"`، و `# CONFIG_LOCALVERSION_AUTO is not set`، و LZ4 كخوارزمية ZRAM افتراضية، و `CONFIG_THERMAL_STATISTICS=y`، و `# CONFIG_RUST_INLINE_HELPERS is not set` لمنع انهيار `__ashmem_init` الناتج عن LLVM 19.1.1/19.0.1). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | تفعيل وحدات معالج SM7325 (`ARCH_YUPIK`، و `SCHED_WALT=m`، و `MMC_SDHCI_MSM=m` وغيرها) داخل `out/lahaina` فقط. |

### جميع مراحل [`build.sh`](../build.sh) حسب ترتيب الاعتماديات
1. **`gki`** — بناء صورة النواة Linux 6.12 GKI `Image` + وحدات GKI (`out/gki`) باستخدام `clang-r536225` و `KBUILD_GENDWARFKSYMS_STABLE=1` و `-D__ANDROID_COMMON_KERNEL__`، بمطابقة تامة لقيم CRC الرسمية في `android16-6.12` KMI (`scripts/aurora/check-kmi.py`).
2. **`config`** — دمج `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` مع `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`، وتشغيل `modules_prepare`، وربط `Module.symvers`/`vmlinux` من `out/gki` داخل `out/lahaina`.
3. **`soc`** — تجهيز `out/soc-repo-staging` (مع الرقع الثلاث) وبناء وحدات SM7325 في `qcom-soc` (بما فيها `af_qrtr.c` مع استدعاء ioctl الخاص بسامسونج `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` لإعادة تشغيل المودم SSR).
4. **`dtbs`** — بناء ملف `yupik.dtb` الأساسي (`DTC_FLAGS=-@`).
5. **`collect`** *(و `hydrate` للتخزين المؤقت في CI)* — تجميع `Image` و `yupik.dtb` والوحدات المجرّدة (stripped) و `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (شاشات AMOLED الأربع لـ A73، ويصدّر `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L، مع وصول `devfreq` نظيف لـ KMI عبر `kernfs_find_and_get`).
8. **`touch`** — `sec_core` (مع `SEC_INPUT_VBUS=1` و `sec_input_vbus_bind_ops()`) + Synaptics S3908 (وضع رفض ضوضاء الشاحن) + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko` (مع بديل تنظيمي لتردد 5 GHz لرموز الدول غير المدعومة مثل `SY` ← `AE`، وفتح التزامن الكامل لـ Wi-Fi 5 GHz مع نقطة الاتصال المتنقلة).
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (يطبق [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) و [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) أصليًا في فضاء النواة دون أي حظر SELinux، وينسخ وسائط `androidboot.*` من `/chosen/bootargs` إلى `/firmware/android` أثناء `first_stage_init`).
11. **`power`** — منظومة طاقة A73 الكاملة (`A73=1`): `sb-core`، `sec-battery`، `sec-direct-charger`، `s2mu106` (MFD، الشاحن، pmeter، مقياس الوقود، MUIC، USB-PD، ومؤشرات LED)، `sm5451-charger`، `a52sxq_usb_glue` (جسر extcon إلى `dwc3-msm`)، `usb_notify_layer` (يدفع عمليات مُشعر VBUS إلى `sec_common_fn`)، `sec_thermistor` (واجهات sysfs لسامسونج + مناطق الحرارة `ap-therm`/`pa-therm`/`wf-therm`)، و `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + مضخمات Cirrus Logic CS35L41 (`snd-soc-wm-adsp`، `snd-soc-cirrus-amp`، `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (محمّل البرامج الثابتة المقسّمة `.mdt`).
14. **`fingerprint`** — بصمة الشاشة البصرية Goodix GW9558X (UDFPS).
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (يدفع مُشعر DRB إلى `msm_drm`).
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko` (غلاف VFS نظيف لـ KMI + ربط مباشر مع `sec_vibrator`).
18. **`oneui`** — وحدات توافق One UI + **`exfat_aurora.ko`** (تعريف exFAT خارجي نظيف لـ KMI مع قراءة استباقية للمجلدات + `blk_start_plug`) + `ntfs3.ko` الأصلي في Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — تشغيل `scripts/aurora/package-zip.sh` (شاملًا تدقيق KMI الصارم عبر `scripts/aurora/check-kmi-modules.py`).

---

## 4. جرد كامل لملفات Device Tree الخاصة بـ A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| الملف | ماذا يضبط |
| --- | --- |
| `a73xq-bringup-overlay.dts` | التراكب الرئيسي للوحة المدمج داخل `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | ملف DTBO النهائي للوحة المغلّف في `dtbo.img` (يطابق `qcom,board-id` في ABL). |
| `a73xq-power.dtsi` | شرائح الطاقة S2MU106 + SM5451، جداول البطارية، MUIC/USB-PD، وحساسات `sec_pa/ap/wf_thermistor` وأطراف ADC (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | متحكم اللمس Synaptics S3908 (`i2c-23`, IRQ TLMM 81)، 4 نسخ firmware حسب `lcd_id`، `support_fod`، `support_vrr`، `support_vbus_notifier` (`support_dex_mode` على `oneui` فقط). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | جميع شاشات AMOLED الأربع الخاصة بـ A73، ساعات DSI، وإعدادات SDE/HBM. |
| `a73xq-audio.dtsi` | مضخمات الستيريو Cirrus Logic CS35L41 (`18-0040`, `18-0041`) وتوجيه Bolero/WCD938x. |
| `a73xq-camera.dtsi` | جميع حساسات الكاميرا الستة (108MP + OIS + شريحة الطاقة S2MPB03). |
| `a73xq-fingerprint.dtsi` | حساس البصمة البصري تحت الشاشة Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | الواي فاي WCN6750 (`icnss2`) والبلوتوث (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | الفيديو Venus V4L2، الرسوميات Adreno 642L، DataIPA، و FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | شريحة NFC من نوع NXP PN547، محرك الاهتزاز DC، وضبط الشبكة Argos. |

---

## 5. مسار التغليف المكوّن من 6 خطوات ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **صورة النواة `Image`:** التحقق من وجود `COMMAND_LINE_SIZE=4096` في `System.map`.
2. **ملف DTB المدمج لـ A73 (`vendor_boot.dtb`):**
   - دمج `a73xq-bringup-overlay.dtbo` داخل `yupik.dtb`.
   - تشغيل [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (يزيل `protocol@80`/`81` من SCMI لتعمل `qcom-pmu-lib`/`memlat` بوضع AP؛ ويصحّح إزاحة L3 EPSS من `0x0920` ← `0x90`).
   - تشغيل [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (يضبط `THERMAL_NO_LIMIT = 0xffffffff`).
   - تشغيل `ipa-iova-fix.sh` (إصلاح IPA IOVA).
   - حقن `/chosen/bootargs` بوسيط **`android_arch_task_struct_size=512`** (ضروري كي لا يفسد WALT بنية `task_struct` ويسبب bootloop)، و `rcu_nocbs=0-7`، و `kpti=0`، و `default_qdisc=fq`، و `deferred_probe_timeout=30`.
3. **ملف DTBO محشوّ (`dtbo.img`) + فحص ABL (`ufdt-host/check.sh`):**
   - يحشو ملف DTBO ويشغّل نفس أداة فحص التراكب `libufdt` التي يستخدمها محمّل الإقلاع في سامسونج/كوالكوم لاكتشاف أي تراكب معطوب قبل التفليش.
4. **سطر أوامر المورّد (`vendor-cmdline.txt`) و Ramdisk الأساسي المجرّد:**
   - جُرّد `vendor_boot-base.img` الأساسي من **94 وحدة قديمة ميتة من نواة 5.4.302** (مما قلّص حجمه من 8.00 MB إلى 1004 KB مع الحفاظ على `header_version=3` و `first_stage_ramdisk/fstab.qcom` وجميع ملفات firmware الأربع للمس Synaptics S3908).
   - يضبط `androidboot.usbcontroller=a600000.dwc3`، و `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`، و `androidboot.aurora.flavor=oneui|aosp`، و `androidboot.a52sxq.k612vb=1` (ضروري لملف `netbpfload.rc` في One UI كي يعمل `netbpfload` التابع لـ Tethering APEX بدلًا من `netbpfload_a52b` الخاص بـ 5.4، مما يمنع `netd1shot-fail`)، و `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
   - في فرع **`aosp`**، يمرّر أيضًا **`androidboot.verifiedbootstate=orange`** ليتعرّف `init` على أن الجهاز مفتوح البوتلودر (متجاوزًا قيمة Samsung ABL الفارغة `androidboot.verifiedbootstate=`) ويحمّل `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`)، مما يحل مشكلة `netd1shot-fail` على LineageOS 24 / Android 17.
5. **Ramdisk وحدات المرحلة الأولى (`first-stage.py` + `a52boot`) + تدقيق KMI الصارم (`check-kmi-modules.py`):**
   - يحدّد الترتيب الدقيق في `depmod`/`modules.load` لوحدات المرحلة الأولى والثانية (تحميل `exfat_aurora.ko` قبل `sdfat.ko`، وتحميل `sec_vibrator.ko` + `dc_vibrator.ko` قبل `adsp_factory_dlkm.ko`).
   - يشغّل [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) على **كل وحدة `.ko` مغلّفة** مقابل [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) (الرموز + قيم CRC بنفس ترتيب `modules.load` بالضبط) — ويُفشل البناء فورًا إذا تسلّل أي رمز غير متوافق مع KMI.
   - في فرع **`aosp`**، يغلّف [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) داخل ramdisk الخاص بـ `vendor_boot` (`ext4`/`f2fs`/`erofs` بدون AVB).
6. **حزمة TWRP ZIP مباشرة (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - يستخدم أداة Rust `a52boot` و `detzip.py` لإنتاج ملف ZIP حتمي قابل للتفليش عبر TWRP في `out-aurora/` مع `SHA256SUMS`.

---

## 6. الفروق الدقيقة بين `oneui` و `aosp` (11 ملفًا فقط!)

| الملف | ما يتغير في فرع `aosp` (تم التحقق منه على **Axion Android 16** و **LineageOS 24**) |
| --- | --- |
| [`build.sh`](../build.sh) | تغيير القيمة الافتراضية لـ `FLAVOR` من `oneui` إلى `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h) و [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c) و [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | توفير واجهة sysfs باسم `fod_pressed` + `sysfs_notify()` المتوقعة من حساس UDFPS في LineageOS/AOSP. |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | إرسال `KEY_BLACK_UI_GESTURE` (`0x1c7`) **فقط** لحدث `SPONGE_EVENT_TYPE_SINGLE_TAP`، مما يلغي الاهتزازات الوهمية عند النقر على منطقة البصمة أثناء فتح القفل على AOSP/Axion. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | تصفير `vdd->finger_mask` و `finger_mask_bl_level` داخل `ss_panel_off_post()` كي لا يعلق وضع HBM أبدًا عند إطفاء الشاشة. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | إزالة `support_dex_mode;` لعدم تسجيل `sec_touchpad` (`INPUT_PROP_POINTER`) على AOSP، مما يزيل مؤشر الفأرة على شاشة القفل بعد الإقلاع (تبقى مفعّلة في `oneui` لوضع DeX). |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) و [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | تفعيل WALT `input_boost` لمدة 80 ms (`1152000` للأنوية الفضية / `1228800` للأنوية الذهبية) وضبط `walt/boost = 0` بشكل محايد على `policy4`/`policy7` في AOSP (تستخدم One UI معزّز اللمس الخاص بسامسونج بدلًا من ذلك). |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh) و `vendor_boot-base.img` | تغليف [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) وضبط `androidboot.verifiedbootstate=orange` لتحميل `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`)، مما يحل مشكلة `netd1shot-fail` على LineageOS 24. |

### تحسينات مشتركة مدمجة في الفرعين معًا (`oneui` و `aosp`)
- **توافق صارم موحّد مع `android16-6.12` GKI KMI:** تجتاز جميع وحدات المورّد فحص `check-kmi-modules.py` مقابل `gki/aarch64/abi.stg`، مما يتيح الاستبدال المباشر بصور GKI خارجية عبر `AnyKernel3` (مثل Google GKI و WildKernels و KernelSU-Next و SUSFS) — راجع القسم 13 للتفاصيل الكاملة.
- **`exfat_aurora.ko`:** تعريف exFAT خارجي نظيف لـ KMI مع قراءة استباقية للمجلدات + `blk_start_plug`، يحلّ محل تعريف `exfat` المدمج غير المرقّع في GKI أثناء `first_stage_init` ليبقى استعراض مجلدات بطاقة SD سريعًا على كلٍ من One UI و AOSP حتى مع صور GKI الخارجية.
- **نسخ `/chosen/bootargs` ← `/firmware/android` (`a52sxq_dsp_boot.ko`):** يستعيد `ro.boot.em.model` و `ro.boot.rp` و `ro.boot.bootloader` واختيار ملف firmware الخاص بـ WPSS Wi-Fi عندما تقتطع صور GKI الخارجية `/proc/cmdline` عند `COMMAND_LINE_SIZE=2048`.
- **استدعاء QRTR ioctl لإعادة تشغيل المودم SSR ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)):** ينفّذ `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) الخاص بسامسونج باستخدام الدالة المصدّرة عبر KMI وهي `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` على `qcom,yupik-modem-pas`، مما يحل مشكلة `RADIO_UNAVAILABLE` (اختفاء IMEI/النطاق الأساسي) أثناء الإقلاع الأول لـ One UI بعد Format Data أو تهيئة CSC.
- **البديل التنظيمي لرموز الدول لتردد 5 GHz Wi-Fi (`qcacld-3.0`):** يحوّل كلٌ من [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) و [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) رموز الدول غير المدعومة (مثل `SY`) إلى `AE` ليبقى اتصال 5 GHz Wi-Fi مفعّلًا.
- **تزامن Wi-Fi 5 GHz مع نقطة الاتصال المتنقلة (`qcacld-3.0`):** يتجاوز [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) إعداد سامسونج `skip_6g_and_indoor_freq_scan=1` في ملف INI (`skip_6g_and_indoor_freq = false`)، ويحافظ [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) على زمن الفحص السلبي المتزامن (110 مللي ثانية) على شريحة WCN6750 غير DBS، مما يُبقي شبكات 5 GHz الداخلية وDFS مرئية وقابلة للاتصال والاستخدام بأقصى سرعة أثناء تفعيل نقطة الاتصال (SoftAP).
- **رفض ضوضاء الشاحن عبر VBUS لمتحكم Synaptics S3908:** يربط `support_vbus_notifier` + `SEC_INPUT_VBUS=1` ميزة `DC_ENABLE_CHARGER_CONNECTED` عبر `sec_input_vbus_bind_ops()`، مما يعالج اللمسات الوهمية أثناء الشحن (`nlvl=255`).
- **`CONFIG_THERMAL_STATISTICS=y`** في `vendor/a73xq_gki.fragment` (إحصائيات لـ Thermal HAL و `dumpsys thermalservice`).
- **مناطق الحرارة القياسية (`ap-therm` و `pa-therm` و `wf-therm`)** مسجّلة مباشرة داخل [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (دون أي تعارض `pinctrl` في DTS ومع بقاء sysfs الخاص بـ One UI دون مساس).
- **مكالمات VoIP (`VOIP_MAX_Q_LEN`)** في [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`، و `.periods_min = 2`، وحجز ديناميكي لكل مكالمة).
- **USB/MTP/ADB (`a52sxq_usb_glue`):** ينشئ `dwc3-msm` المسار `/sys/class/udc/a600000.dwc3` ديناميكيًا عند توصيل الكابل (`EXTCON_USB=true`)؛ لذا فإن خلو `/sys/class/udc` عند عدم التوصيل هو سلوك متوقّع تمامًا.
- **KernelSU (LKM):** يعمل بنظافة فورًا لأن `Image` نواة GKI 6.12.97 غير معدّلة.

---

## 7. كيفية البناء من الصفر (محليًا أو عبر GitHub Actions)

### متطلبات النظام المضيف (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
سلاسل الأدوات المطلوبة:
- **AOSP Clang `clang-r536225`** *(سلسلة الأدوات الرسمية لـ `android16-6.12` المطابقة لـ `build.config.constants`)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`** مع الهدف `aarch64-unknown-linux-musl` + مكوّن `rust-src`
- **`pahole >= 1.28`**

*(أسهل اختصار: انسخ المستودع "Fork" وشغّل [`.github/workflows/build.yml`](../.github/workflows/build.yml) عبر GitHub Actions — فهو يجلب كل سلسلة أدوات تلقائيًا، ويخزّن كل مرحلة مؤقتًا، ويشغّل تدقيق KMI الصارم، وينشر حزمة TWRP ZIP القابلة للتفليش إلى **GitHub Releases** و **GitHub Actions Artifacts** و **Gofile**.)*

### أوامر البناء المحلي
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# بناء كامل + حزمة TWRP zip (لـ AOSP أو One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# إعادة بناء تزايدية سريعة لمرحلة واحدة + إعادة تغليف zip (مثل power أو touch أو audio):
./build.sh power zip
```

---

## 8. قائمة التحقق للتشخيص على الهاتف (Termux + Root)

| العَرض | الأمر في Termux (`su`) | ما الذي تتحقق منه |
| --- | --- | --- |
| **فشل تعريف / مشكلة إقلاع** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | ابحث عن `probe failed` أو `-ENOENT` (ملف firmware مفقود) أو `Unknown symbol` أو `Call trace`. |
| **مؤشر فأرة / لمس غريب** | `su -c 'getevent -lp'` | ابحث عن أجهزة تحمل `INPUT_PROP_POINTER` (مثل `sec_touchpad`) أو `REL_X`/`BTN_MOUSE`. |
| **البطارية / الحرارة** | `su -c 'dumpsys battery; dumpsys thermalservice'` | تحقق من درجات الحرارة (`AP`، `PA`، `BAT`)، و `capacity`، و `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | مع توصيل كابل USB يجب أن يظهر `a600000.dwc3` و `mtp,adb`. |
| **وسائط إقلاع GKI خارجية / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | تحقق من تحميل `exfat_aurora` ومن أن `/firmware/android` ينسخ `em.model` و `rp` و `bootloader`. |
| **ضبط تعزيز لمس WALT** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | اختبار فوري لتعزيز اللمس دون إعادة ترجمة. |
| **الكاميرا / الحساسات / الصوت** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | تأكد من وجود 6 كاميرات (`0..4, 54`)، و 33 حساسًا + UDFPS، وبطاقة الصوت `lahaina-yupikidp-snd-card`. |

بهذه الخريطة الكاملة (**قاعدة QCM6490/ACK ← أقل تعديلات في النواة ← مراحل `build.sh` الـ 14 ← ملفات DTS وجسور 5.4←6.12 ← One UI مقابل AOSP ← التشخيص على الهاتف**)، دعنا نتعمق الآن في **الآليات الهندسية منخفضة المستوى** لتتقن بحق كل طبقة من طبقات جلب Linux 6.12.

---

## 9. تشريح عملية الإقلاع في Galaxy A73 5G (ABL ← Linux 6.12 ← Android)

فهم **ما يحدث في الثواني القليلة الأولى بعد الضغط على زر التشغيل** هو ما يفصل التخمين عن هندسة النواة الحقيقية:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Reads boot.img (Image + PROCA magic at 0x28)"]
    A --> C["Reads vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Reads dtbo.img (a73xq-realboot-dtbo.dtbo matched by board-id)"]
    B --> E["2. ABL applies DTBO onto DTB (libufdt) and concatenates cmdlines"]
    C --> E
    D --> E
    E --> F["3. Jumps into Linux 6.12 Image (Clean GKI or 3rd-party AnyKernel3)"]
    F --> G["4. First-Stage Init (loads ramdisk modules, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot mirrors /chosen/bootargs -> /firmware/android; mounts /data (ICE raw keys)"]
    H --> I["6. Second-Stage Init (loads techpack/*.ko + reads ro.boot.* from DT)"]
    I --> J["7. Android HALs, SurfaceFlinger, Zygote -> Home Screen"]
```

### "الأسرار" الخمسة التي بدونها لا يقلع جهاز سامسونج بنواة 5.4 على Linux 6.12
تُضبط هذه الإعدادات في [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) وملف `modules.options` داخل ramdisk:

| الإعداد | الموقع | لماذا هو إلزامي |
| --- | --- | --- |
| **توقيع PROCA السحري (`0xecefecef` عند الإزاحة `0x28`)** | ترويسة `Image` الخام (`PROCA_MAGIC=1`) | يفحص محمّل الإقلاع ABL في سامسونج هذه البايتات الأربع في ترويسة نواة ARM64؛ وبدونها قد يرفض الإقلاع أو يفشل. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | برنامج TrustZone (TZ) من جيل 5.4 لا يدعم SHM Bridge الخاص بـ 6.12؛ تركه مفعّلًا يسبب فشل/انهيار استدعاءات TZ SCM. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **حرج لقسم `/data`!** تتوقع البرامج الثابتة من جيل 5.4 مفاتيح ICE الخام (Inline Crypto Engine) بدلًا من HWKM في 6.12؛ وبدون ذلك يفشل فك تشفير/ربط `/data`. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | يعلّق فحص تعريفات الصوت/ADSP (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) حتى ينتهي إقلاع ADSP، مما يمنع حالات السباق (race conditions) أثناء الإقلاع. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | يضبط عتبة رفع تردد معالج الرسوميات Adreno 642L. |

### كيف يبني `first-stage.py` ترتيب وحدات الـ Ramdisk
يحسم [`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) تلقائيًا أي وحدات `.ko` يجب أن توضع داخل ramdisk الخاص بـ `vendor_boot`:
1. يبدأ من قائمة Lahaina الرسمية من كوالكوم (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. يستبعد الوحدات الخاصة بـ Snapdragon 888 فقط (`SM8350_ONLY`: `gcc-sm8350.ko`، `dispcc-sm8350.ko`، `pinctrl-lahaina.ko`، `qnoc-lahaina.ko`، إلخ).
3. يضيف وحدات USB (`dwc3-msm.ko`، `phy-msm-snps-hs.ko`، `phy-msm-ssusb-qmp.ko`)، وأزرار/GPIOs الخاصة بالـ PMIC (`pinctrl-spmi-gpio.ko`، `qcom-pon.ko`، `pm8941-pwrkey.ko`)، ووحدة `exfat_aurora.ko` (مرتّبة قبل `sdfat.ko`).
4. يتتبع `modules.dep` بشكل متكرر بحيث **يحرص `modules.load` دائمًا على تحميل الاعتماديات قبل الوحدات التي تستهلكها**.

---

## 10. أمثلة عملية بلغة C: نقل تعريف من 5.4 إلى Linux 6.12 يدويًا

أنماط حقيقية **قبل (Linux 5.4)** مقابل **بعد (Linux 6.12)** ستصادفها باستمرار عند نقل تعريفات سامسونج وكوالكوم:

### 1) إرجاع `remove()` للقيمة `void`
```c
/* قبل (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* بعد (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) دالة `i2c_driver.probe` بدون المعامل الثاني
```c
/* قبل (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* بعد (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) دالتا `class_create()` و `strscpy()`
```c
/* قبل (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* بعد (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) تسجيل منطقة حرارة بدون نقاط عتبة (مثال حقيقي من [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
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

### 5) حل خطأ `Unknown symbol` في الوحدات الخارجية (`KBUILD_EXTRA_SYMBOLS`)
كلما استدعت وحدة في `techpack/samsung/power/` رمزًا مصدّرًا من `sec_core.ko` أو `qcom-soc`، يحتاج `modpost` إلى قيم CRC لتلك الرموز. ولهذا السبب يمرّر [`build.sh`](../build.sh):
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **نصيحة:** إذا فشل تحميل وحدة بسبب `Unknown symbol foo (err -2)` في `dmesg`، فتحقق من ثلاثة أمور: (1) أن الوحدة المزوّدة للرمز مدرجة **قبلها** في `modules.load`، و (2) أن `foo` مُصدّر عبر `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` من نفس بناء `Module.symvers`، و (3) إذا كنت تستهدف صور GKI خارجية، فتأكد من وجود `foo` في [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) بقيمة CRC مطابقة.

---

## 11. كيفية قراءة انهيار النواة (Kernel Panic) وإيجاد سطر C الدقيق

عندما تنهار النواة ويظهر في `dmesg` أو `/sys/fs/pstore/console-ramoops-0`:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
حدّد **ملف C ورقم السطر الدقيق** باستخدام الملف الثنائي **غير المجرّد (unstripped)** (الذي يحتوي رموز التصحيح):
```bash
# لانهيار داخل النواة الأساسية (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# لانهيار داخل وحدة .ko (استخدم ملف .ko غير المجرّد، وليس المجرّد في out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### تفسير أشهر رموز الخطأ في `dmesg`:
- **`-ENOENT (-2)`:** ملف firmware مفقود (تحقق من `firmware_class.path` في سطر الأوامر ومن `/vendor/firmware*`) أو رمز نواة مفقود (`Unknown symbol`).
- **`-ENOTTY (-25)`:** استدعاء ioctl غير مدعوم (على سبيل المثال، السبب وراء حاجة RILD في سامسونج إلى `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` في `af_qrtr.c`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** خاصية مفقودة في DTS أو قيمة خارج النطاق المسموح.
- **`-EBUSY (-16)`:** تعارض موارد (مثل تعريفَين يطالبان بنفس GPIO/pinctrl، أو كون UDC مشغولًا).
- **`-EPROBE_DEFER (-517)`:** التعريف ينتظر مزوّدًا آخر (ساعة، منظم جهد، IIO، ناقل) — إذا بقي مؤجلًا إلى الأبد، فافحص `cat /sys/kernel/debug/devices_deferred`!

---

## 12. الصيانة طويلة الأمد: إبقاء Aurora Kernel حيّة ومحدّثة

### إضافة خيار Kconfig جديد بأمان
1. لخيارات GKI الأساسية (مثل `CONFIG_THERMAL_STATISTICS=y`)، أضفها إلى [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. لخيارات وحدات معالج SM7325، أضفها إلى [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. اختبر دمج الإعدادات مبدئيًا قبل البناء:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. في GitHub Actions، أي تعديل تحت `arch/arm64/configs/` يقوم تلقائيًا بتدوير مفتاح التخزين المؤقت `aurora-base` ويطلق إعادة بناء نظيفة لنواة GKI.

### إبقاء `oneui` و `aosp` متزامنين بسهولة
- نفّذ إصلاحات النواة والتعريفات المشتركة على فرع **`oneui`** كالتزامات نظيفة ومركّزة.
- انقلها إلى فرع **`aosp`** عبر `git cherry-pick <hash>` (بحيث تبقى الفروق بين الفرعين محصورة في الملفات الـ 11 المذكورة في القسم 6 فقط).
- في الالتزامات الخاصة بالتوثيق فقط (`README.md` و `docs/`)، ضمّن `[skip ci]` في عنوان الالتزام حتى لا يستهلك CI دقائق البناء دون داعٍ.

---

## 13. هندسة التوافق الصارم مع `android16-6.12` GKI KMI (دعم AnyKernel3 الخارجي)

بدءًا من **Aurora Kernel v1.9**، يتمتع كلٌ من فرعي **`oneui`** و **`aosp`** بتوافق موحّد وصارم بنسبة **100% مع `android16-6.12` KMI** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`). يعني هذا أن كل وحدة `.ko` للمورّد داخل `vendor_boot.img` تستورد فقط الرموز المصدّرة في واجهة `android16-6.12` ABI المجمّدة من جوجل، مما يتيح للمستخدمين تفليش صور Google GKI الرسمية أو **WildKernels** أو **KernelSU-Next** أو **SUSFS** بصيغة `AnyKernel3.zip` / `Image` مباشرة فوق `boot.img` دون أي أخطاء `Unknown symbol`.

### كيف حقّقت Aurora نظافة KMI بنسبة 100% (دون أي تراجع في الميزات)

1. **مواءمة سلسلة الأدوات وقيم CRC:**
   - تستخدم **`clang-r536225`** الرسمية لـ `android16-6.12`، وتمرّر **`KBUILD_GENDWARFKSYMS_STABLE=1`** و **`-D__ANDROID_COMMON_KERNEL__`**، وتتحقق من قيم CRC في `Module.symvers` عبر [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py).
   - تعطّل `CONFIG_RUST_INLINE_HELPERS` في `a73xq_gki.fragment` كي يُخرج `rustup` Rust 1.82.0 (LLVM 19.1.1) ملفات `.o` مباشرة بدلًا من تمرير bitcode الخاص بـ LLVM 19.1.1 إلى `clang-r536225` المبني على LLVM 19.0.1 (وهو ما كان يسبب سابقًا خطأ ترجمة في `__ashmem_init` يؤدي إلى انهيار إقلاع عند 0.43 ثانية).

2. **إزالة جميع استدعاءات `__symbol_get()` / `__symbol_put()` عبر `techpack/`:**
   - تُزال `__symbol_get` و `__symbol_put` في أنوية GKI الصارمة. استبدلت Aurora كل خطاف عابر للوحدات بتسجيل دفع مباشر أو مؤشرات تهيئة بيانات ضعيفة آمنة لمعمارية arm64 (`R_AARCH64_ABS64`):
     - `msm_drm` ↔ `dev_ril_bridge`: يصدّر `msm_drm` الدالة `ss_a52_drb_set_registrar()`، وتقوم `dev_ril_bridge_init()` بدفع `register_dev_ril_bridge_event_notifier`.
     - `sec_common_fn` ↔ `vbus_notifier`: يصدّر `sec_common_fn` الدالة `sec_input_vbus_bind_ops()`، وتقوم `vbus_notifier_init()` بدفع عمليات مُشعر VBUS (للحفاظ على وضع رفض ضوضاء الشاحن).
     - `adsp_factory_dlkm` ↔ `sec_vibrator`: تحميل `sec_vibrator.ko` + `dc_vibrator.ko` مباشرة قبل `adsp_factory_dlkm.ko` للربط المباشر.
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` ← `sched-walt`: ربط `sched_set_boost()` عبر مؤشر ضعيف `R_AARCH64_ABS64` (حيث تُحمَّل `sched-walt.ko` مبكرًا في بذور المرحلة الأولى).

3. **استبدال الرموز الـ 15 المتبقية غير المتوافقة مع KMI عبر 7 وحدات:**
   - `msm_kgsl.ko`: يصل إلى `governor`/`available_governors` في `devfreq` عبر الدوال المصدّرة في KMI وهي `kernfs_find_and_get()` + `sysfs_ops` بدلًا من `filp_open`/`kernel_read`/`kernel_write`.
   - `adsp_factory_dlkm.ko`: ينفّذ `filp_open`/`vfs_read`/`vfs_write` في `compat612.h` عبر الدوال المصدّرة في KMI وهي `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` (مع `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`).
   - `a52sxq_bwcompat.ko` و `a52sxq_dsp_boot.ko` و `a52sxq_vrr_state.ko`: تضمين `kernfs_get()` و `kobject_get_unless_zero()` بشكل مباشر (inline)؛ واستبدال `device_reprobe()` بالدوال المصدّرة في KMI وهي `device_release_driver()` + `device_attach()`.
   - `sdfat.ko`: تضمين `vfs_parse_fs_param_source()` مباشرة، وبناء `fs_context` المستهدف عبر `put_fs_context()` / `module_put()` + `init_fs_context`.
   - `platform_dlkm.ko`: تضمين `snd_power_wait()` مباشرة باستخدام `snd_power_ref`/`unref`/`get_state`.

4. **نسخ وسائط الإقلاع لصور GKI الخارجية ذات حد 2048 بايت ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)):**
   - يلحق محمّل الإقلاع Samsung ABL نحو 2.6 كيلوبايت من معاملات `androidboot.*` بعد أسطر أوامر DTB والمورّد (نحو 3.6 كيلوبايت إجمالًا). وتستخدم صور GKI الخارجية القياسية `COMMAND_LINE_SIZE=2048` فتقتطع `/proc/cmdline`، مما يفقد `ro.boot.em.model` و `ro.boot.rp` (المطلوب من `wifi_firmware.rc` لاختيار firmware الخاص بـ WPSS Wi-Fi) و `ro.boot.bootloader` (مما يجعل `sm7325-common` libinit يعود افتراضيًا إلى A52s).
   - تقرأ وحدة `a52sxq_dsp_boot.ko` مسار شجرة العتاد الحية `/chosen/bootargs` غير المقتطع أثناء `first_stage_init`، وتنسخ كل معامل `androidboot.<key>=<val>` إلى `/firmware/android/<key>` باستخدام واجهات OF المصدّرة في KMI (`of_chosen`، `of_find_node_opts_by_path`، `of_get_property`، `of_get_child_by_name`، `of_add_property`)، بحيث يملأ `init` في المرحلة الثانية كل خاصية `ro.boot.*` بنظافة.

5. **وحدة exFAT خارجية نظيفة لـ KMI (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)):**
   - تغلّف شجرة `fs/exfat` المرقّعة في Aurora (`exfat_dir_readahead` + `blk_start_plug`) كوحدة مورّد نظيفة لـ KMI تُحمَّل قبل `sdfat.ko` في `first_stage_init`.
   - عند `module_init()`، تلغي تسجيل نظام الملفات المدمج غير المرقّع `exfat` في GKI وتسجّل نفسها باسم `exfat` (باستخدام أسماء ذاكرة SLUB مخصّصة لتفادي أي تصادم)، مما يضمن سرعة استعراض مجلدات بطاقة SD حتى على صور AnyKernel3 GKI الخارجية.

6. **التدقيق التلقائي في CI والتغليف ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)):**
   - يعمل تلقائيًا داخل `package-zip.sh` و GitHub Actions، مدقّقًا كل ملف `.ko` مغلّف بنفس ترتيب `modules.load` الدقيق مقابل [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg).

### مصفوفة توافق صور AnyKernel3 GKI الخارجية
| الهدف | الحالة | ملاحظات |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **مستقر** | تم التحقق منه مع صور `android16-6.12` GKI خارجية (مثل `android16-6.12 KMI 7` عبر AnyKernel3). |
| **`oneui` (One UI 9)** | **تم التحقق منه** | يعمل مع كلٍ من `boot.img` الخاص بـ Aurora وصور `android16-6.12` AnyKernel3 GKI الخارجية. |
| **`oneui` (One UI 8)** | **أبقِ `boot.img` الخاص بـ Aurora** | يعمل بناء `oneui` الخاص بـ Aurora بنظافة على One UI 8، بينما تتوقف صور AnyKernel3 GKI الخارجية عند رسوم الإقلاع على One UI 8. |
| **إصدارات LTS غير المجمّدة / الإصدارات الرئيسية الأخرى** | **غير مدعوم** | تؤدي إصدارات LTS غير المجمّدة (مثل `6.12.117 LTS`) أو الإصدارات الرئيسية المختلفة (مثل `6.18-android17`) إلى كسر `module_layout` / قيم CRC لرموز KMI أثناء `first_stage_init`. |

بهذا الدليل الهندسي المتكامل من البداية إلى النهاية، يمكن لأي شخص فهم وتشخيص وتطوير نواة Linux 6.12 على Galaxy A73 5G باستقلالية تامة!

---

## 14. كيف تعمل واجهة Samsung One UI (8 و9) والبصمة بثبات على نواة Linux 6.12 GKI

من الأسئلة المتكررة بين مطوّري النواة: *"كيف تعمل واجهة Samsung One UI وخدمات النظام/Knox ومستشعر البصمة الضوئي بثبات كامل على Linux 6.12 رغم أن الهاتف صدر بنواة Linux 5.4 وملفات vendor مغلقة المصدر؟"*

### 1. تعريفات نواة سامسونج مفتوحة المصدر (GPL) مقابل ملفات Userspace المغلقة
- **تعريفات نواة سامسونج ليست مغلقة المصدر:** بموجب رخصة GPLv2 تنشر سامسونج كامل شيفرة C لتعريفات النواة عبر `opensource.samsung.com`. لا يستخدم Aurora أي ملفات `.ko` مسبقة البناء؛ بل جرى نقل جميع تعريفات سامسونج (`freecess` و`sec_argos` و`input_booster` و`sdp_dek` و`sec-battery` و`s2mu106` و`sm5451` و`synaptics_ts` و`fingerprint` و`sec_panel_notifier_v2` و`sec_audio_sysfs` و`ufs_sec_sysfs` و`blk_sec_stats`) بلغة C من 5.4 إلى واجهات Linux 6.12 وبناؤها خارج الشجرة داخل `vendor_boot.img`.
- **لماذا تستمر مكتبات HAL المغلقة بالعمل:** تعمل مكتبات `/vendor/lib64/*` في **فضاء المستخدم (userspace)**، وتعمل البرمجيات الثابتة على المعالجات المساعدة، وتعمل تطبيقات الثقة (Keymaster وGatekeeper والبصمة) داخل **TrustZone**، وتتواصل مع النواة حصريًا عبر **`/sys` و`/dev` و`ioctl`**. وبحفظ نفس المسارات والواجهات تمامًا كما في 5.4، تعمل One UI 8 و9 بثبات طبيعي.

### 2. وحدات توافق One UI (`techpack/samsung/oneui/`)
تُحمَّل بترتيب حتمي أثناء `first_stage_init` (وتُتخطّى وحدات `ONEUI_ONLY` تلقائيًا في نسخ `aosp`):
- **`freecess.ko`** (تجميد تطبيقات الخلفية في One UI)، و**`sdp_dek.ko`** (Knox SDP لخدمة `vold`)، و**`sec_argos.ko`**، و**`input_booster.ko`**، و**`cpufreq_limit.ko`** (مع مطابقة أقرب تردد في `gpu_max_clock` لمنع أخطاء `-ERANGE` في SSRM/HyPer)، و**`a52sxq_vrr_state.ko`** (120 هرتز VRR)، و**`sec-battery.ko`** (`s2mu106` + `sm5451`)، و**`ufs_sec_sysfs.ko`**، و**`blk_sec_stats.ko`**، و**`exfat_aurora.ko` / `sdfat.ko`**، و**`hid-samsung.ko`**.

### 3. البصمة الضوئية وجسر TrustZone 5.4
تتكامل أربع طبقات معًا دون المساس ببرمجية TrustZone الأصلية:
1. **جسر TZ / TEE (`techpack/secure/`):** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`** (تحويل تخصيصات ION القديمة إلى DMA-BUF في 6.12) + `qcom_scm a52_no_shm_bridge=1`.
2. **المستشعر ومسارات سامسونج:** `fingerprint.ko` (Goodix GW9558X) + `fingerprint_sysfs.ko` (`/sys/class/fingerprint/*`).
3. **إضاءة الشاشة العالية HBM (`techpack/display/`):** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` لمزامنة قناع البصمة الضوئية عبر شاشات AMOLED الأربع.
4. **تشفير UFS المباشر (`ICE_RAW=1`):** `qcom_ice a52_no_hwkm=1` و`ufshcd_crypto_qti a52_raw_keys=1` لتشغيل تشفير FBE لقسم `/data`.

### 4. معالجات الإقلاع والمودم والذاكرة الخاصة بسامسونج
- **`COMMAND_LINE_SIZE=4096`** مع نسخ `/chosen/bootargs` إلى `/firmware/android` (`a52sxq_dsp_boot.ko`)، وترويسة **PROCA (`0xecefecef`)**، ونداء QRTR **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`** (إصلاح IMEI في الإقلاع الأول)، وميزة **Linux 6.12 Multi-zRAM + Writeback** (`zsmalloc.ko` + `zram.ko`).

---

## 15. الشكر والتقدير (أساس `a52s` / `a52sxq` و SM7325)

- [**@kusti420**](https://github.com/kusti420) — أساس جلب نواة Linux 6.12 لمنصة SM7325 / Galaxy A52s 5G (`a52sxq`) وجميع مكونات `a52*` / `a52sxq*`.
- [**@Simon1511**](https://github.com/Simon1511) — نواة AOSP LineageOS لـ `sm7325` / `a73xq` وتعديلات UDFPS/HBM.
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — مرجع Nova-Kernel لمنصة SM7325.
- [**@utkustnr**](https://github.com/utkustnr) — مرجع MCK.
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA.
- [**@eversonsouzz**](https://github.com/eversonsouzz) — نقل Aurora Kernel لهاتف Galaxy A73 5G (`a73xq`)، وهندسة GKI KMI الصارمة، والصيانة.
