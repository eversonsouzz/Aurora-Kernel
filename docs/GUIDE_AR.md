# الدليل الشامل: كيفية جلب وفهم وبناء نواة Linux 6.12 لجهاز Galaxy A73 5G (`a73xq` — Aurora Kernel)

يجمع هذا الدليل **كافة التفاصيل التقنية** حول كيفية جلب وبناء نواة **Aurora Kernel (Linux 6.12.81)** لهاتف **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — لكل من **One UI** و **AOSP / LineageOS** (تم التحقق من الإقلاع بنجاح على **Axion Android 16**).

كُتب هذا الدليل بأسلوب تعليمي واضح لكي يتمكن **أي شخص** من فهم المشروع وإعادة بنائه وتعديله وتشخيص أعطاله **بنفسه دون الحاجة إلى الذكاء الاصطناعي**.

---

## 1. كيف يعمل هاتف صدر عام 2022 بنواة Linux 5.4 على نواة Linux 6.12؟

يعتمد هاتف Galaxy A73 5G على معالج **Qualcomm Snapdragon 778G (`SM7325` / الاسم الرمزي `yupik`)** الذي صدر رسميًا بنواة **Linux 5.4**. نقل هاتف مباشرة من 5.4 إلى 6.12 من الصفر يكاد يكون مستحيلًا عادةً، لكن ما جعل ذلك ممكنًا في عائلة SM7325 هو وجود شريحة شقيقة:

- تُنتج كوالكوم شريحة صناعية/IoT باسم **QCM6490 (`yupik-iot` / `katmai`)**، وهي عمليًا **نفس السيليكون والعتاد** الموجود في Snapdragon 778G (`SM7325`).
- ونظرًا لأن شريحة QCM6490 مخصصة للدعم طويل الأمد، واصلت كوالكوم (**CodeLinaro / CLO**) دعم تعريفات المعالج رسميًا حتى **Linux 6.12**.
- تعتمد نواة Aurora Kernel على **3 ركائز**:
  1. **نواة GKI الأساسية:** نواة أندرويد المشتركة من جوجل (**ACK `android16-6.12-2026-06_r3`**, إصدار `Linux 6.12.81`).
  2. **تعريفات المعالج (`SM7325` / `QCM6490`):** شجرة `techpack/qcom-soc/` + حزم كوالكوم `techpack/` (معالج الرسوميات Adreno 642L، الشاشة MSM DRM، الكاميرا Spectra، الصوت Bolero/Q6، الفيديو Venus، الواي فاي والبلوتوث WCN6750، المودم DataIPA/RMNET، و SecureMSM).
  3. **تعريفات اللوحة الخاصة بهاتف Galaxy A73 5G (`techpack/samsung/` + DTS):** منظومة الطاقة والشحن S2MU106 + SM5451، اللمس Synaptics S3908، جميع شاشات AMOLED الأربع الخاصة بـ A73، بصمة الشاشة البصرية Goodix GW9558X، مضخمات الصوت الستيريو Cirrus Logic CS35L41، شريحة NFC من نوع NXP PN547، محرك الاهتزاز، وحساسات ADSP.

> [!NOTE]
> **لماذا لا يحتوي المستودع على 1.3 مليون التزام (commit) من تاريخ Linux؟**
> يتجاوز تاريخ Git الكامل لنواة Linux + ACK 6.12 حجم **4 جيجابايت**، مما يبطئ الاستنساخ على Termux و GitHub Actions ويصطدم بحدود الرفع في GitHub. لذلك يبدأ المستودع بـ **4 التزامات أساسية نظيفة مرتبة حسب الطبقات** (`ACK 6.12.81` ← `qcom-soc` ← تعريفات كوالكوم `techpack/*` ← تعريفات وملفات DTS الخاصة بـ A73 + `build.sh` + CI)، وكل تعديل لاحق يُحفظ بتاريخ التزامات عادي وواضح.

---

## 2. خارطة الطريق الكاملة: كيفية جلب نواة Linux 6.12 من الصفر (7 مراحل)

إذا أردت تعلم **كيف يتم نقل جهاز أندرويد من نواة 5.4 إلى Linux 6.12 من البداية**، فهذه هي المراحل الهندسية السبع الفعلية:

### المرحلة 1 — إيجاد قاعدة Linux 6.12 للمعالج (SoC)
- تحقق مما إذا كان معالجك (أو شريحة IoT شقيقة له) مدعومًا رسميًا على Linux 6.12 في CodeLinaro (بالنسبة لـ SM7325: **QCM6490 / `yupik-iot`**).
- احصل على نواة **Google ACK `android16-6.12`** وشجرة **`qcom-soc` 6.12** مع ملف الإعدادات الفرعي (`lahaina_perf.fragment`).

### المرحلة 2 — أقل قدر ممكن من التعديلات على نواة ACK الأساسية (للحفاظ على GKI)
في Aurora Kernel نترك نواة ACK شبه غير معدلة للحفاظ على توافق GKI (ولهذا السبب يعمل **KernelSU LKM** مباشرة دون الحاجة لتعديلات داخل النواة!). نحتاج تعديلين أساسيين فقط:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): رفع `COMMAND_LINE_SIZE` إلى **`4096`** — لأن محمّل الإقلاع في سامسونج (ABL) يضيف نحو 3.2 كيلوبايت من وسائط الإقلاع؛ القيمة الافتراضية `2048` تقطع السطر وتمنع الإقلاع.
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): إصلاح توافق نظام الملفات exFAT مع تخزين أندرويد/سامسونج.

### المرحلة 3 — بناء نواة GKI (`out/gki`) + تجهيز `qcom-soc` (`out/lahaina`)
- جهّز أدوات البناء المطابقة لـ ACK 6.12 (`AOSP Clang r547379`، و `Rust 1.82.0` مع `aarch64-unknown-linux-musl` و `rust-src`، و `bindgen 0.69.5`، و `pahole >= 1.28`).
- ابنِ `Image` + `Module.symvers` في `out/gki` باستخدام `gki_defconfig` + `vendor/a73xq_gki.fragment`.
- نفّذ **تجهيز `qcom-soc`** (دالة `ensure_soc_staging()` داخل `build.sh`): تنسخ `drivers/` و `net/` والملفات المذكورة في `techpack/qcom-soc/common_sources.bzl` إلى `out/soc-repo-staging`، وتدمج فوقها `techpack/qcom-soc/` وتطبّق **3 رقع توافق**:
  - `drivers/regulator/fixed.c` + `fixed.diff` ← `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` ← `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` ← `virtio_net.c`
- هيّئ `out/lahaina` مع `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`، وابنِ وحدات المعالج (`.ko`) وملف DTB الأساسي `yupik.dtb` مع الرموز (`DTC_FLAGS=-@`).

### المرحلة 4 — بناء شجرة العتاد (DTB + DTBO) وجسور التوافق بين 5.4 و 6.12
- استخرج ملفات DTB/DTBO الأصلية للهاتف ونظّمها حسب الأنظمة الفرعية في `arch/arm64/boot/dts/samsung/a73xq/`.
- تحقق دائمًا من التراكبات (overlays) عبر `fdtoverlay` و `ufdt-host/check.sh` (يحاكي فحص محمّل الإقلاع ABL قبل التفليش).
- طبّق إصلاحات التوافق مع البرامج الثابتة (firmware) من جيل 5.4 (مفصّلة في القسم 5).

### المرحلة 5 — الإقلاع الأول (First-Stage Mount + السجلات)
- **القاعدة الذهبية:** لا تحاول تشغيل الكاميرا والصوت والواي فاي في اليوم الأول!
- ضع في ramdisk المرحلة الأولى (`vendor_boot`) الحد الأدنى فقط لتشغيل التخزين UFS (`/system`، `/vendor`، `/data`) والوصول إلى ADB: الساعات (`clk_qcom`, `gcc_sc7280`)، منظمات الجهد، RPMh، pinctrl، IOMMU، UFS (`ufs_qcom`)، `qcom-qmp-phy`، `dwc3-msm`، و PON/watchdog.
- إذا حدث bootloop قبل ADB، اسحب `/sys/fs/pstore` أو `sec_log` من TWRP لقراءة سبب الانهيار (panic).

### المرحلة 6 — نقل تعريفات اللوحة (`techpack/`) نظامًا تلو الآخر
بعد نجاح الإقلاع والوصول إلى `dmesg` و `logcat`، انقل الأنظمة بهذا الترتيب:
1. **الشاشة + اللمس** (للحصول على صورة وتفاعل).
2. **الطاقة / البطارية / USB** (S2MU106 + SM5451 + `sec-battery` + جسر `a52sxq_usb_glue` extcon ← `dwc3-msm`).
3. **الرسوميات (`msm_kgsl`) + الفيديو (`msm-vidc` مع `.mdt`) + الصوت (Bolero + Cirrus CS35L41)**.
4. **الواي فاي / البلوتوث (`qcacld-3.0`, `icnss2`) + المودم (`dataipa`, `datarmnet`, `dev_ril_bridge`)**.
5. **الكاميرا (Spectra 6.12) + البصمة (Goodix GW9558X) + NFC (PN547) + الحساسات (ADSP)**.

> [!TIP]
> **أشهر تغييرات واجهات Linux من 5.4 إلى 6.12 عند نقل التعريفات:**
> - أصبحت دوال `platform_driver.remove` و `i2c_driver.remove` تُرجع `void` بدلًا من `int`.
> - دالة `i2c_driver.probe` تأخذ معاملًا واحدًا فقط `(struct i2c_client *)` دون `i2c_device_id`.
> - دالة `class_create("name")` لم تعد تأخذ `THIS_MODULE`.
> - أُزيلت `strlcpy()` ← استبدلها بـ `strscpy()`.
> - دوال `of_get_named_gpio` القديمة ← انتقل إلى واجهة `gpiod`.
> - مناطق الحرارة بدون trips ← استخدم `thermal_tripless_zone_device_register()` مع `thermal_zone_device_enable()`.

### المرحلة 7 — مواءمة الرومات + سكربت بناء موحّد + CI
- احصر الفروق بين `oneui` و `aosp` في أقل عدد ممكن من الملفات (6 ملفات فقط!).
- اجمع جميع المراحل في `build.sh` موحّد وفعّل GitHub Actions (`.github/workflows/build.yml`) مع تخزين مؤقت لكل مرحلة.

---

## 3. معمارية GKI 2.0 وخريطة المراحل الـ 14 في `build.sh`

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 out-of-tree techpack/ module stages (.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + ramdisk + TWRP ZIP)"]
```

### ملفات الإعدادات (لماذا لا يوجد `a73xq_defconfig` واحد شامل؟)
| الملف | الوظيفة |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | قاعدة GKI الرسمية من جوجل (تبقى نظيفة لتسهيل تحديثات 6.12.x). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | تعديلات Aurora البسيطة على GKI (`CONFIG_LOCALVERSION="-Aurora"`، و ZRAM LZ4 افتراضيًا، و `CONFIG_THERMAL_STATISTICS=y`). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | تفعيل وحدات المعالج SM7325 (`ARCH_YUPIK`، و `SCHED_WALT=m`، و `MMC_SDHCI_MSM=m` وغيرها) في مرحلة `out/lahaina` فقط. |

### جميع مراحل [`build.sh`](../build.sh) حسب ترتيب الاعتماديات
1. **`gki`** — بناء صورة النواة `Image` ووحدات GKI في `out/gki`.
2. **`config`** — دمج `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` مع `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`، وتشغيل `modules_prepare` وربط `Module.symvers`/`vmlinux`.
3. **`soc`** — تجهيز `out/soc-repo-staging` (مع الرقع الثلاث) وبناء وحدات المعالج SM7325.
4. **`dtbs`** — بناء ملف `yupik.dtb` الأساسي (`DTC_FLAGS=-@`).
5. **`collect`** *(و `hydrate` للتخزين المؤقت)* — تجميع `Image` و `yupik.dtb` والوحدات المجردة و `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (شاشات AMOLED الأربع لـ A73) + `qfprom-sys` + `msm_kgsl` (Adreno 642L).
8. **`touch`** — `sec_core` + Synaptics S3908 + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`.
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (يطبق [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) و [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) من داخل النواة دون أي حظر SELinux).
11. **`power`** — منظومة طاقة A73 الكاملة (`A73=1`): `sb-core`، `sec-battery`، `sec-direct-charger`، `s2mu106`، `sm5451-charger`، `a52sxq_usb_glue` (جسر extcon لـ `dwc3-msm`)، `usb_notify_layer`، `sec_thermistor` (مع مناطق `ap-therm`/`pa-therm`/`wf-therm`)، و `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + مضخمات Cirrus Logic CS35L41 + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (تحميل firmware المقسم `.mdt`).
14. **`fingerprint`** — بصمة الشاشة البصرية Goodix GW9558X.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`.
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko`.
18. **`oneui`** — وحدات توافق One UI + `ntfs3.ko` الأصلي في Linux 6.12.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — استدعاء `scripts/aurora/package-zip.sh`.

---

## 4. جرد كامل لملفات Device Tree الخاصة بـ A73 (`arch/arm64/boot/dts/samsung/a73xq/`)

| الملف | ماذا يضبط |
| --- | --- |
| `a73xq-bringup-overlay.dts` | التراكب الرئيسي المدمج مباشرة داخل `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | ملف DTBO النهائي في `dtbo.img` (يطابق `qcom,board-id` في ABL). |
| `a73xq-power.dtsi` | شرائح S2MU106 + SM5451، جداول البطارية، MUIC/USB-PD، وحساسات `sec_pa/ap/wf_thermistor` مع أطراف ADC. |
| `a73xq-touch.dtsi` | متحكم اللمس Synaptics S3908 (`i2c-23`, IRQ TLMM 81)، 4 نسخ firmware حسب `lcd_id`، `support_fod`، `support_vrr` (و `support_dex_mode` في `oneui` فقط). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | شاشات AMOLED الأربع الخاصة بـ A73 وساعات DSI وإعدادات SDE/HBM. |
| `a73xq-audio.dtsi` | مضخمات الستيريو Cirrus Logic CS35L41 (`18-0040`, `18-0041`) ومسارات Bolero/WCD938x. |
| `a73xq-camera.dtsi` | حساسات الكاميرا الستة (بما فيها 108MP + OIS + S2MPB03). |
| `a73xq-fingerprint.dtsi` | حساس البصمة البصري Goodix GW9558X. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | الواي فاي WCN6750 (`icnss2`) والبلوتوث (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | الفيديو Venus V4L2، الرسوميات Adreno 642L، DataIPA، و FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NFC (NXP PN547)، محرك الاهتزاز DC، وضبط الشبكة Argos. |

---

## 5. خطوات التغليف الـ 6 ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **صورة النواة `Image`:** التحقق من وجود `COMMAND_LINE_SIZE=4096` في `System.map`.
2. **ملف DTB المدمج (`vendor_boot.dtb`):**
   - دمج `a73xq-bringup-overlay.dtbo` فوق `yupik.dtb`.
   - تشغيل [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (إزالة `protocol@80`/`81` من SCMI لتشغيل `qcom-pmu-lib`/`memlat` بوضع AP؛ وتصحيح إزاحة L3 EPSS من `0x0920` إلى `0x90`).
   - تشغيل [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (تحويل حدود التبريد إلى `THERMAL_NO_LIMIT = 0xffffffff`).
   - تشغيل `ipa-iova-fix.sh` لإصلاح IPA IOVA.
   - حقن `/chosen/bootargs` مع **`android_arch_task_struct_size=512`** (ضروري لكي لا يفسد WALT بنية `task_struct` ويسبب bootloop)، مع `rcu_nocbs=0-7` و `kpti=0` و `default_qdisc=fq` و `deferred_probe_timeout=30`.
3. **ملف DTBO (`dtbo.img`) + فحص ABL (`ufdt-host/check.sh`):**
   - فحص التراكب بنفس أداة `libufdt` المستخدمة في محمّل الإقلاع لاكتشاف أي خطأ قبل التفليش.
4. **سطر أوامر vendor (`vendor-cmdline.txt`):**
   - ضبط `androidboot.usbcontroller=a600000.dwc3` و `firmware_class.path` و `androidboot.aurora.flavor=oneui|aosp`.
5. **Ramdisk المرحلة الأولى (`first-stage.py` + `a52boot`):**
   - حساب ترتيب التحميل الدقيق للوحدات (`depmod` / `modules.load`).
   - في فرع **`aosp`**، يُدمج [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) داخل ramdisk الخاص بـ `vendor_boot` (يدعم `ext4`/`f2fs`/`erofs` بدون AVB).
6. **حزمة TWRP ZIP مباشرة (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - استخدام أداة Rust `a52boot` و `detzip.py` لإنتاج ملف ZIP جاهز للتفليش في `out-aurora/` مع `SHA256SUMS`.

---

## 6. الفروق الدقيقة بين `oneui` و `aosp` (6 ملفات فقط!)

| الملف | التعديل الموجود في فرع `aosp` (مُختبر على **Axion Android 16**) |
| --- | --- |
| [`build.sh`](../build.sh) | تغيير القيمة الافتراضية `FLAVOR` من `oneui` إلى `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h) و [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c) و [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | إضافة واجهة sysfs باسم `fod_pressed` مع `sysfs_notify()` التي يقرأها حساس UDFPS في LineageOS/AOSP عند وضع الإصبع على البصمة. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | تصفير `vdd->finger_mask` و `finger_mask_bl_level` عند إطفاء الشاشة (`ss_panel_off_post`) لمنع تعلق سطوع HBM. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | إزالة `support_dex_mode;` لعدم تسجيل `sec_touchpad` (`INPUT_PROP_POINTER`) في AOSP، مما يزيل ظهور مؤشر الفأرة على شاشة القفل بعد الإقلاع (ويبقى مفعّلًا في `oneui` لدعم DeX). |

### تحسينات إضافية مطبّقة في الفرعين
- **`CONFIG_THERMAL_STATISTICS=y`** في `vendor/a73xq_gki.fragment` (إحصائيات أجهزة التبريد لـ Thermal HAL و `dumpsys thermalservice`).
- **مناطق الحرارة القياسية (`ap-therm` و `pa-therm` و `wf-therm`)** مسجّلة مباشرة داخل [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) بدون أي تعارض `pinctrl` في DTS مع الحفاظ على واجهة One UI سليمة.
- **مكالمات VoIP (`VOIP_MAX_Q_LEN`)** في [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (ضبط `.buffer_bytes_max` لـ 10 فترات مع `.periods_min = 2` وحجز ديناميكي لكل مكالمة).
- **استجابة اللمس في AOSP (WALT `input_boost`):** في [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) يكون `input_boost` صفرًا لأن One UI تمتلك معزّز لمس خاصًا بها؛ أما في AOSP فتفعيل boost خفيف (`1152000 0 0 0 1228800 0 0 0` لمدة `80 ms` و `policy4/7/walt/boost = 0`) يزيل أي تأخر طفيف عند الخروج من الخمول.
- **USB / MTP / ADB (`a52sxq_usb_glue`):** يقوم `dwc3-msm` بإنشاء `/sys/class/udc/a600000.dwc3` تلقائيًا عند توصيل الكابل (`EXTCON_USB=true`)؛ لذا فإن خلو `/sys/class/udc` عند فصل الكابل سلوك طبيعي تمامًا.
- **KernelSU (LKM):** يعمل مباشرة دون تعديلات إضافية لأن `Image` نواة GKI 6.12.81 نظيفة.

---

## 7. كيفية البناء من الصفر (محليًا أو عبر GitHub Actions)

### المتطلبات (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
أدوات البناء المطلوبة:
- **AOSP Clang `clang-r547379`** + **`bindgen 0.69.5`**
- **Rust `1.82.0`** مع الهدف `aarch64-unknown-linux-musl` ومكوّن `rust-src`
- **`pahole >= 1.28`**

*(أسهل طريقة: انسخ المستودع "Fork" وشغّل [`.github/workflows/build.yml`](../.github/workflows/build.yml) عبر GitHub Actions — يقوم بتنزيل الأدوات تلقائيًا مع التخزين المؤقت ورفع ملف ZIP الجاهز على GitHub Artifacts و Gofile.)*

### أوامر البناء المحلي
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r547379/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# بناء كامل + حزمة TWRP ZIP (لـ AOSP أو One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# إعادة بناء مرحلة واحدة فقط + إعادة التغليف (مثل power أو touch أو audio):
./build.sh power zip
```

---

## 8. قائمة التحقق للتشخيص على الهاتف (Termux + Root بدون ذكاء اصطناعي)

| المشكلة | الأمر في Termux (`su`) | ما الذي تبحث عنه |
| --- | --- | --- |
| **فشل تعريف أو خطأ إقلاع** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | ابحث عن `probe failed` أو `-ENOENT` (نقص firmware) أو `Call trace`. |
| **مؤشر فأرة أو لمس غير طبيعي** | `su -c 'getevent -lp'` | تحقق من وجود أي جهاز يحمل `INPUT_PROP_POINTER` (مثل `sec_touchpad`) أو `REL_X`/`BTN_MOUSE`. |
| **البطارية والحرارة** | `su -c 'dumpsys battery; dumpsys thermalservice'` | تحقق من قراءات `AP` و `PA` و `BAT` ونسبة الشحن. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | عند توصيل الكابل يجب ظهور `a600000.dwc3` و `mtp,adb`. |
| **بطء خفيف باللمس على AOSP** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | اختبار فوري لتعزيز اللمس دون إعادة بناء. |
| **الكاميرا والحساسات والصوت** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | تأكد من ظهور 6 كاميرات (`0..4, 54`) و 33 حساسًا + UDFPS وبطاقة الصوت `lahaina-yupikidp-snd-card`. |

بعد هذه الخريطة الشاملة (**قاعدة QCM6490/ACK ← تعديلات النواة البسيطة ← مراحل `build.sh` الـ 14 ← ملفات DTS وجسور 5.4←6.12 ← فروق One UI و AOSP ← التشخيص العملي**)، دعنا نتعمق الآن في **الآليات الهندسية منخفضة المستوى** لتتقن كل طبقة من طبقات جلب Linux 6.12.

---

## 9. تشريح عملية الإقلاع في Galaxy A73 5G (من ABL إلى Linux 6.12 ثم Android)

فهم **ما يحدث في الثواني الأولى بعد الضغط على زر التشغيل** هو ما يميّز المطور الذي يحل المشكلات علميًا عمّن يخمّن:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Reads boot.img (Image + PROCA magic at 0x28)"]
    A --> C["Reads vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Reads dtbo.img (a73xq-realboot-dtbo.dtbo matched by board-id)"]
    B --> E["2. ABL applies DTBO onto DTB (libufdt) and concatenates cmdlines"]
    C --> E
    D --> E
    E --> F["3. Jumps into Linux 6.12 Image (Clean GKI)"]
    F --> G["4. First-Stage Init (loads critical ramdisk modules + fstab.qcom)"]
    G --> H["5. Mounts /system, /vendor, /data (UFS + ICE raw keys)"]
    H --> I["6. Second-Stage Init (loads techpack/*.ko + a52sxq_dsp_boot)"]
    I --> J["7. Android HALs, SurfaceFlinger, Zygote -> Home Screen"]
```

### "الأسرار" الخمسة التي بدونها لا يقلع هاتف سامسونج 5.4 على Linux 6.12
تُضبط هذه القيم في [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) وملف `modules.options` داخل ramdisk:

| الإعداد | موضعه | لماذا هو ضروري |
| --- | --- | --- |
| **توقيع PROCA (`0xecefecef` عند الإزاحة `0x28`)** | ترويسة ملف `Image` (`PROCA_MAGIC=1`) | يفحص محمّل الإقلاع ABL هذه البايتات الأربع في ترويسة نواة ARM64؛ وبدونها قد يرفض الإقلاع. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | برنامج TrustZone من جيل 5.4 لا يدعم SHM Bridge الحديث في 6.12؛ تعطيله يمنع انهيار استدعاءات TZ الآمنة. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **حرج لقسم `/data`!** يتوقع firmware 5.4 مفاتيح ICE الخام (raw keys) بدلًا من HWKM في 6.12؛ وبدونه يفشل فك تشفير `/data`. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | يؤجل فحص تعريفات الصوت و ADSP (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) حتى يكتمل إقلاع ADSP، مما يمنع تعارض التوقيت أثناء الإقلاع. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | يضبط عتبة رفع تردد معالج الرسوميات Adreno 642L. |

### كيف يرتّب `first-stage.py` وحدات الـ Ramdisk تلقائيًا
يقوم [`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) بحساب الوحدات (`.ko`) التي يجب وضعها في ramdisk الخاص بـ `vendor_boot`:
1. يبدأ من قائمة كوالكوم الرسمية (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. يزيل الوحدات الخاصة بـ Snapdragon 888 فقط (`SM8350_ONLY`: `gcc-sm8350.ko`، `dispcc-sm8350.ko`، `pinctrl-lahaina.ko`...).
3. يضيف وحدات USB (`dwc3-msm.ko`، `phy-msm-snps-hs.ko`، `phy-msm-ssusb-qmp.ko`) وأزرار/GPIOs الخاصة بالـ PMIC (`pinctrl-spmi-gpio.ko`، `qcom-pon.ko`، `pm8941-pwrkey.ko`).
4. يقرأ `modules.dep` بشكل متكرر ليكتب `modules.load` بحيث **تُحمَّل كل اعتمادية دائمًا قبل الوحدة التي تحتاجها**.

---

## 10. أمثلة عملية بلغة C: نقل تعريف من 5.4 إلى 6.12 يدويًا

أمثلة حقيقية **قبل (Linux 5.4)** و **بعد (Linux 6.12)** ستواجهها باستمرار أثناء نقل تعريفات سامسونج وكوالكوم:

### 1) دالة `remove()` تُرجع `void`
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

### 3) `class_create()` و `strscpy()`
```c
/* قبل (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* بعد (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) تسجيل منطقة حرارة بدون trips (مثال حقيقي من [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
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
عندما تستدعي وحدة في `techpack/samsung/power/` دالة مصدّرة من `sec_core.ko` أو `qcom-soc`، يحتاج `modpost` إلى قيم CRC لتلك الرموز، ولذلك يمرّر [`build.sh`](../build.sh):
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **ملاحظة:** إذا ظهر خطأ `Unknown symbol foo (err -2)` في `dmesg`، تأكد من أمرين: (1) أن الوحدة المُصدّرة لـ `foo` تُحمَّل **قبلها** في `modules.load`، و (2) أن `foo` مُصدّرة عبر `EXPORT_SYMBOL` أو `EXPORT_SYMBOL_GPL` من نفس بناء `Module.symvers`.

---

## 11. كيفية قراءة انهيار النواة (Kernel Panic) وإيجاد السطر الدقيق في الكود

عندما تنهار النواة ويظهر في `dmesg` أو `/sys/fs/pstore/console-ramoops-0`:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
لتحديد **ملف `.c` ورقم السطر الدقيق** استخدم الملف **غير المجرد (unstripped)** الذي يحتوي رموز التصحيح:
```bash
# لانهيار داخل النواة الأساسية (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# لانهيار داخل وحدة .ko (استخدم ملف .ko الأصلي، وليس النسخة المجردة داخل out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### معاني أشهر رموز الخطأ في `dmesg`:
- **`-ENOENT (-2)`:** ملف firmware مفقود (تحقق من `firmware_class.path` ومجلدات `/vendor/firmware*`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** خاصية ناقصة في DTS أو قيمة غير صالحة.
- **`-EBUSY (-16)`:** تعارض موارد (مثل تعريفَين يتنازعان على نفس GPIO/pinctrl أو UDC مشغول).
- **`-EPROBE_DEFER (-517)`:** التعريف ينتظر موردًا آخر (ساعة، منظم جهد، IIO) لم يجهز بعد — إذا بقي معلقًا افحص `cat /sys/kernel/debug/devices_deferred`!

---

## 12. الصيانة المستمرة: كيف تطور النواة مستقبلًا؟

### إضافة خيار Kconfig جديد بأمان
1. إذا كان خيارًا في نواة GKI الأساسية (مثل `CONFIG_THERMAL_STATISTICS=y`)، أضفه في [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. إذا كان لوحدة معالج SM7325، أضفه في [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. اختبر الدمج قبل البناء:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. في GitHub Actions، أي تعديل داخل `arch/arm64/configs/` يغيّر مفتاح التخزين المؤقت `aurora-base` تلقائيًا ويعيد بناء GKI بنظافة.

### مزامنة فرعي `oneui` و `aosp` بسهولة
- نفّذ الإصلاحات العامة في فرع **`oneui`** بالتزامات نظيفة وصغيرة.
- انقلها إلى **`aosp`** باستخدام `git cherry-pick <hash>` (بحيث تبقى الفروق محصورة في الملفات الستة في القسم 6 فقط).
- لتعديلات التوثيق فقط (`README.md` و `docs/`)، أضف `[skip ci]` في رسالة الالتزام لتوفير وقت GitHub Actions.

بهذا المرجع الهندسي الكامل، يمكن لأي مطور أو متعلم فهم وتصحيح وتطوير نواة Linux 6.12 على Galaxy A73 5G باستقلالية تامة!
