# 完全技術ガイド：Galaxy A73 5G（`a73xq` — Aurora Kernel）における Linux 6.12 の立ち上げ・構造理解・ビルド方法

このドキュメントでは、**Samsung Galaxy A73 5G（`SM-A736B` / `a73xq` / Snapdragon 778G）** 向けに **Aurora Kernel v2.1（Linux 6.12.97）** をどのように立ち上げ、厳格な GKI KMI 互換性に合わせて強化し、ビルドしているかの**あらゆる技術的詳細**を網羅しています。対象は **One UI（One UI 8 & 9）** と **AOSP / LineageOS**（**Axion Android 16** および **LineageOS 24 / Android 17** で検証済み）の両方です。

**誰でも**ステップバイステップで、独立してすべてを学習・再現・改変・デバッグできるように執筆されています。

---

## 1. なぜ 2022 年のスマートフォン（Linux 5.4）で Linux 6.12 が動くのか？

Galaxy A73 5G は **Qualcomm Snapdragon 778G（`SM7325` / コードネーム `yupik`）** を搭載しており、出荷時は **Linux 5.4** でした。通常、スマートフォンを 5.4 から一気に 6.12 へゼロから引き上げるのはほぼ不可能ですが、SM7325 でこれを可能にしたのが兄弟チップである IoT 向け SoC の存在です。

- Qualcomm は産業用・IoT 向けに **QCM6490（`yupik-iot` / `katmai`）** を製造しており、これは Snapdragon 778G（`SM7325`）と実質的に**同一のシリコン**を共有しています。
- QCM6490 は長期 IoT サポート対象であるため、Qualcomm（**CodeLinaro / CLO**）が **Linux 6.12** まで公式に SoC ドライバを保守してきました。
- Aurora Kernel は以下の **3 つの柱** を組み合わせて構成されています：
  1. **GKI コア：** Google Android Common Kernel（**ACK `android16-6.12-2026-12_r7`**、Linux `6.12.97`、KMI 7）。厳格な `android16-6.12` KMI（`gki/aarch64/abi.stg`）に完全準拠。
  2. **SoC ドライバ（`SM7325` / `QCM6490`）：** `techpack/qcom-soc/` + Qualcomm `techpack/` ツリー（Adreno 642L GPU、MSM DRM ディスプレイ、Spectra カメラ、Bolero/Q6 オーディオ、Venus ビデオ、WCN6750 Wi-Fi/BT、DataIPA/RMNET モデム、SecureMSM）。
  3. **Galaxy A73 5G ボードドライバ（`techpack/samsung/` + DTS）：** S2MU106 + SM5451（チャージャー／燃料ゲージ／MUIC／USB-PD／LED）、Synaptics S3908 タッチスクリーン（VBUS 充電ノイズ除去モード付き）、全 4 種の A73 AMOLED パネル、Goodix GW9558X 光学式指紋センサー、Cirrus Logic CS35L41 ステレオアンプ、NXP PN547 NFC、バイブレータ、ADSP センサー、および `exfat_aurora.ko`。

> [!NOTE]
> **なぜこのリポジトリには 130 万件の Linux コミット履歴が含まれていないのか？**
> Linux と ACK 6.12 の完全な Git 履歴は **4 GB** を超え、GitHub のプッシュ／パックサイズ制限に達し、Termux や CI でのクローンを大幅に遅くします。Aurora は **4 つのクリーンな階層化ベースコミット**（`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → A73 ドライバ／DTS + `build.sh` + CI）から開始し、その上のすべての変更を通常のコミット単位の履歴として管理しています。

---

## 2. 完全ロードマップ：Linux 6.12 をゼロから立ち上げる方法（7 フェーズ）

Linux 5.4 世代の Qualcomm/Samsung 端末で **1 日目から Linux 6.12 を立ち上げる方法** を学びたい場合は、以下の実際のエンジニアリング 7 フェーズに従ってください。

### フェーズ 1 — Linux 6.12 の SoC ベースを見つける
- 対象の SoC（または兄弟の IoT チップ）が Qualcomm CLO で Linux 6.12 を公式サポートしているか確認します（SM7325 の場合は **QCM6490 / `yupik-iot`**）。
- **Google ACK `android16-6.12`**、**CLO `qcom-soc` 6.12 ツリー**、およびそのベンダー設定フラグメント（`lahaina_perf.fragment`）を入手します。

### フェーズ 2 — 最小限のコア ACK パッチを適用する（GKI をクリーンに保つ！）
Aurora Kernel では、厳格な `android16-6.12` GKI 互換性を維持するため、ACK コアにはほとんど手を加えません（これこそ **KernelSU LKM** やサードパーティ製 `AnyKernel3` GKI イメージがインツリーパッチなしでそのまま動作する理由でもあります）。Aurora 独自の `Image` に含まれるコア編集はわずか 2 箇所のみです：
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h)：`COMMAND_LINE_SIZE` を **`4096`** に設定します。Samsung の ABL ブートローダーは約 3.2 KiB の bootargs を追加するため、Linux デフォルトの `2048` では途中で切り捨てられてしまいます。*（サードパーティ製 2048 バイト GKI イメージ向けには、`a52sxq_dsp_boot.ko` が切り捨てられていない `/chosen/bootargs` を `/firmware/android` へミラーリングする仕組みも備えています — セクション 13 参照。）*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c)：Android / Samsung ストレージでの SD カードフォルダ一覧表示を高速化するための、exFAT ディレクトリ先読み（readahead）+ `blk_start_plug` 最適化。*（パッチ未適用のサードパーティ製 GKI イメージ向けには、アウトオブツリーの KMI クリーンな **`exfat_aurora.ko`** も同梱しています — セクション 13 参照。）*

### フェーズ 3 — クリーンな GKI（`out/gki`）のビルド + `qcom-soc` のステージング（`out/lahaina`）
- `android16-6.12` と完全一致するツールチェインを準備します（**`AOSP Clang r536225`**、`Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`、`bindgen 0.69.5`、`pahole >= 1.28`）。
- **`KBUILD_GENDWARFKSYMS_STABLE=1`** と **`-D__ANDROID_COMMON_KERNEL__`** を指定して、`out/gki`（`gki_defconfig` + `vendor/a73xq_gki.fragment`）で `Image` + `Module.symvers` をビルドします。また `CONFIG_RUST_INLINE_HELPERS` を無効化します（LLVM 19.1.1 rustc ビットコードと LLVM 19.0.1 clang の不整合による `__ashmem_init` の誤コンパイルを防ぐため）。
- **`qcom-soc` ステージング**（`build.sh` 内の `ensure_soc_staging()`）を実行します：`drivers/`、`net/`、および `techpack/qcom-soc/common_sources.bzl` に記載されたファイルを `out/soc-repo-staging` へ配置し、`techpack/qcom-soc/` を重ねて **3 つの互換性 diff** を適用します：
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` を指定して `out/lahaina` を構成し、SM7325 SoC モジュールをビルドし、シンボル付き（`DTC_FLAGS=-@`）で `yupik.dtb` をビルドします。

### フェーズ 4 — デバイスツリー（DTB + DTBO）の組み立てと 5.4 → 6.12 ファームウェアブリッジ
- 実機から純正 DTB/DTBO を抽出し、`arch/arm64/boot/dts/samsung/a73xq/` 配下にサブシステムごとにボードノードを整理します。
- オーバーレイは必ず `fdtoverlay` と `ufdt-host/check.sh` で検証します（フラッシュ**前**に Samsung ABL の検証をシミュレート）。
- 5.4 ファームウェア向けブリッジ修正を適用します（詳細はセクション 5 およびセクション 9 を参照）。

### フェーズ 5 — 初回起動（First-Stage マウント + コンソール）
- **ブリングアップの鉄則：** 初日からカメラ・オーディオ・Wi-Fi まで一気に動かそうとしてはいけません！
- `vendor_boot` の first-stage ramdisk には、UFS（`/system`、`/vendor`、`/data`）のマウントと ADB 到達に必要最小限のモジュールのみを配置します：クロック（`clk_qcom`、`gcc_sc7280`）、レギュレータ、RPMh、pinctrl、IOMMU、UFS（`ufs_qcom`）、`qcom-qmp-phy`、`dwc3-msm`、および PON／ウォッチドッグ。
- ADB 到達前にパニックした場合は、TWRP から `/sys/fs/pstore` または `sec_log` を取得して原因を特定します。

### フェーズ 6 — ボードドライバ（`techpack/`）をサブシステムごとに 1 つずつ移植する
端末が起動して `dmesg` + `logcat` が取れるようになったら、以下の順序でサブシステムを立ち上げます：
1. **ディスプレイ + タッチ**（画面表示 + 操作 + VBUS 充電ノイズ除去）。
2. **電源 / バッテリー / USB**（S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`）。
3. **GPU（`msm_kgsl`）+ ビデオ（`.mdt` 対応 `msm-vidc`）+ オーディオ（Bolero + Cirrus CS35L41）**。
4. **Wi-Fi / BT（`qcacld-3.0`、`icnss2`）+ モデム（`dataipa`、`datarmnet`、`dev_ril_bridge`、QRTR SSR ioctl）**。
5. **カメラ（Spectra 6.12）+ 光学式指紋（Goodix GW9558X）+ NFC（PN547）+ センサー（ADSP）**。

> [!TIP]
> **Linux 5.4 → 6.12 のドライバ移植で最も頻繁に遭遇する API 変更：**
> - `platform_driver.remove` と `i2c_driver.remove` の戻り値が（`int` ではなく）`void` に変更。
> - `i2c_driver.probe` の引数が `(struct i2c_client *)` のみに変更（`const struct i2c_device_id *` が廃止）。
> - `class_create("name")` が `THIS_MODULE` を受け取らなくなった。
> - `strlcpy()` が削除された → `strscpy()` に置換。
> - 旧式の `of_get_named_gpio` → `gpiod` または更新版ヘルパーへ移行。
> - トリップポイントなしのサーマルゾーン → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`。
> - 厳格な GKI KMI モジュールでは `__symbol_get()`/`__symbol_put()` を避け、必要に応じて `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` をインポートする必要がある（セクション 13 参照）。

### フェーズ 7 — ROM 向け適応、厳格な KMI 監査、単一ビルドスクリプト、および CI
- One UI と AOSP の差分は最小限かつ明確に保ちます（両ブランチ間でわずか 11 ファイルのみ！）。
- パッケージされるすべての `.ko` を `scripts/aurora/check-kmi-modules.py` によって `gki/aarch64/abi.stg` に対して自動監査します。
- すべてのステージを再現可能な単一の `build.sh` にまとめ、ステージ別キャッシュと **GitHub Releases**・**GitHub Actions Artifacts**・**Gofile** への自動公開を備えた GitHub Actions（`.github/workflows/build.yml`）を構築します。

---

## 3. GKI 2.0 アーキテクチャと `build.sh` 全 14 ステージの構成図

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 のアウトオブツリー techpack/ モジュールステージ (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB 修正 + DTBO ufdt + check-kmi-modules.py + ramdisk + TWRP ZIP)"]
```

### 設定ファイル（なぜ単一のモノリシックな `a73xq_defconfig` を使わないのか）
| ファイル | 役割 |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | アップストリームの Google GKI ベース（無改変のまま維持）。 |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora GKI の上書き設定（`CONFIG_LOCALVERSION="-Aurora"`、`# CONFIG_LOCALVERSION_AUTO is not set`、LZ4 デフォルト ZRAM、`CONFIG_THERMAL_STATISTICS=y`、LLVM 19.1.1/19.0.1 の `__ashmem_init` パニックを防ぐための `# CONFIG_RUST_INLINE_HELPERS is not set`）。 |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | `out/lahaina` のみで SM7325 SoC モジュール（`ARCH_YUPIK`、`SCHED_WALT=m`、`MMC_SDHCI_MSM=m` など）を有効化。 |

### [`build.sh`](../build.sh) の全ステージ（依存関係順）
1. **`gki`** — `clang-r536225`、`KBUILD_GENDWARFKSYMS_STABLE=1`、`-D__ANDROID_COMMON_KERNEL__` を用いて Linux 6.12 GKI `Image` + GKI モジュール（`out/gki`）をビルドし、公式 `android16-6.12` KMI CRC と一致させます（`scripts/aurora/check-kmi.py`）。
2. **`config`** — `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` 付きで `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` をマージし、`modules_prepare` を実行して `out/gki` の `Module.symvers`/`vmlinux` を `out/lahaina` へリンクします。
3. **`soc`** — `out/soc-repo-staging` をステージング（3 つのパッチ適用）し、SM7325 `qcom-soc` モジュールをビルドします（Samsung の `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` モデム SSR ioctl を含む `af_qrtr.c` を含む）。
4. **`dtbs`** — ベースとなる `yupik.dtb` をビルドします（`DTC_FLAGS=-@`）。
5. **`collect`** *（キャッシュ済み CI 用の `hydrate` を含む）* — `Image`、`yupik.dtb`、strip 済みモジュール、および `out/sdk` を収集します。
6. **`secure`** — `ioncompat` + `securemsm`。
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm`（全 4 種の A73 AMOLED パネル、`ss_a52_drb_set_registrar()` をエクスポート）+ `qfprom-sys` + `msm_kgsl`（Adreno 642L、KMI クリーンな `kernfs_find_and_get` による devfreq アクセス）。
8. **`touch`** — `sec_core`（`SEC_INPUT_VBUS=1` および `sec_input_vbus_bind_ops()` 付き）+ Synaptics S3908（充電ノイズ除去モード付き）+ `sec_vibrator` + `dc_vibrator`。
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`（`SY` などの未対応国コードを `AE` へフォールバックする 5 GHz 規制対応、および 5 GHz Wi-Fi とモバイルホットスポットの同時利用アンロック付き）。
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot`（[`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) と [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) を SELinux 拒否ゼロでカーネル空間からネイティブ適用し、`first_stage_init` 中に `/chosen/bootargs` の `androidboot.*` を `/firmware/android` へミラーリング）。
11. **`power`** — A73 の完全な電源スタック（`A73=1`）：`sb-core`、`sec-battery`、`sec-direct-charger`、`s2mu106`（MFD、チャージャー、pmeter、燃料ゲージ、MUIC、USB-PD、LED）、`sm5451-charger`、`a52sxq_usb_glue`（`dwc3-msm` への extcon ブリッジ）、`usb_notify_layer`（VBUS ノティファイア ops を `sec_common_fn` へプッシュ）、`sec_thermistor`（Samsung sysfs + `ap-therm`/`pa-therm`/`wf-therm` サーマルゾーン）、`s2mpb03`。
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41（`snd-soc-wm-adsp`、`snd-soc-cirrus-amp`、`snd-soc-cs35l41-i2c`）+ `sec_audio_sysfs`。
13. **`video`** — Venus/iris2 `msm-vidc.ko`（分割 `.mdt` ファームウェアローダー）。
14. **`fingerprint`** — Goodix GW9558X 光学式 UDFPS。
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`（DRB ノティファイアを `msm_drm` へプッシュ）。
16. **`nfc`** — NXP PN547 `nfc_sec.ko`。
17. **`sensors`** — `adsp_factory_dlkm.ko`（KMI クリーンな VFS ラッパー + `sec_vibrator` 直接バインディング）。
18. **`oneui`** — One UI 互換モジュール + **`exfat_aurora.ko`**（ディレクトリ先読み + `blk_start_plug` 付きのアウトオブツリー KMI クリーン exFAT ドライバ）+ ネイティブ Linux 6.12 `ntfs3.ko`。
19. **`camera`** — Spectra 6.12 `camera.ko`（`CAM_CONF=a73xq_camera_conf.h`）+ `i2c-gpio.ko`。
20. **`zip`** — `scripts/aurora/package-zip.sh` を実行（`scripts/aurora/check-kmi-modules.py` による厳格な KMI 監査を含む）。

---

## 4. Galaxy A73 デバイスツリー完全一覧（`arch/arm64/boot/dts/samsung/a73xq/`）

| ファイル | 設定内容 |
| --- | --- |
| `a73xq-bringup-overlay.dts` | `yupik.dtb`（`vendor_boot`）にマージされるメインのボードオーバーレイ。 |
| `a73xq-realboot-dtbo.dts` | `dtbo.img` にパッケージされる最終ボード DTBO（ABL の `qcom,board-id` で照合）。 |
| `a73xq-power.dtsi` | S2MU106 + SM5451 PMIC、バッテリーテーブル、MUIC/USB-PD、`sec_pa/ap/wf_thermistor`、および ADC ピン（PM7325 GPIO1/3/4）。 |
| `a73xq-touch.dtsi` | Synaptics S3908（`i2c-23`、IRQ TLMM 81）、`lcd_id` 別の 4 種ファームウェア、`support_fod`、`support_vrr`、`support_vbus_notifier`（`support_dex_mode` は `oneui` のみ）。 |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | 全 4 種の A73 AMOLED パネル、DSI クロック、および SDE/HBM 設定。 |
| `a73xq-audio.dtsi` | Cirrus Logic CS35L41 ステレオアンプ（`18-0040`、`18-0041`）+ Bolero/WCD938x ルーティング。 |
| `a73xq-camera.dtsi` | 全 6 個のカメラセンサー（108MP + OIS + S2MPB03 PMIC）。 |
| `a73xq-fingerprint.dtsi` | Goodix GW9558X 画面内光学式指紋センサー。 |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750（`icnss2`）および Bluetooth（`bt/bt-node.dtsi`）。 |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2、Adreno 642L、DataIPA、FastRPC/ADSP。 |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC、DC バイブレータ、Argos ネットワークチューニング。 |

---

## 5. 6 ステップのパッケージングパイプライン（[`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh)）

1. **カーネル `Image`：** `System.map` 内で `COMMAND_LINE_SIZE=4096` であることを検証します。
2. **マージ済み A73 DTB（`vendor_boot.dtb`）：**
   - `a73xq-bringup-overlay.dtbo` を `yupik.dtb` へマージします。
   - [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) を実行します（`qcom-pmu-lib`/`memlat` が AP モードで動作するよう SCMI `protocol@80`/`81` を削除し、L3 EPSS オフセットを `0x0920` → `0x90` に修正）。
   - [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) を実行します（`THERMAL_NO_LIMIT = 0xffffffff` を設定）。
   - `ipa-iova-fix.sh` を実行します（IPA IOVA 修正）。
   - `/chosen/bootargs` に **`android_arch_task_struct_size=512`**（WALT が `task_struct` を破壊してブートループするのを防ぐため必須）、`rcu_nocbs=0-7`、`kpti=0`、`default_qdisc=fq`、`deferred_probe_timeout=30` を注入します。
3. **パディング済み DTBO（`dtbo.img`）+ ABL 検証（`ufdt-host/check.sh`）：**
   - DTBO をパディングし、Samsung/Qualcomm ABL が使用するのと同じ `libufdt` オーバーレイチェッカーを実行して、フラッシュ前に壊れたオーバーレイを検出します。
4. **ベンダー cmdline（`vendor-cmdline.txt`）およびスリム化済みベース Ramdisk：**
   - ベースの `vendor_boot-base.img` から **94 個の不要な旧 5.4.302 モジュールを削除**しています（`header_version=3`、`first_stage_ramdisk/fstab.qcom`、および全 4 種の Synaptics S3908 タッチファームウェアを保持したまま、8.00 MB から 1004 KB へ削減）。
   - `androidboot.usbcontroller=a600000.dwc3`、`firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`、`androidboot.aurora.flavor=oneui|aosp`、`androidboot.a52sxq.k612vb=1`（One UI の `netbpfload.rc` が 5.4 用の `netbpfload_a52b` ではなく Tethering APEX の `netbpfload` を実行するようにし、`netd1shot-fail` を防ぐため必須）、`clk_ignore_unused pd_ignore_unused regulator_ignore_unused` を設定します。
   - **`aosp`** ではさらに **`androidboot.verifiedbootstate=orange`** を渡します。これにより `init` がブートローダーアンロック済み端末として認識し（Samsung ABL の空の `androidboot.verifiedbootstate=` を上書き）、`/debug_ramdisk/adb_debug.prop`（`ro.bpf.kver_override=6.12.97`）が読み込まれ、LineageOS 24 / Android 17 での `netd1shot-fail` が解消されます。
5. **First-stage モジュール Ramdisk（`first-stage.py` + `a52boot`）+ 厳格な KMI 監査（`check-kmi-modules.py`）：**
   - first-stage と second-stage モジュールの正確な `depmod`/`modules.load` 読み込み順を解決します（`exfat_aurora.ko` を `sdfat.ko` より先に、`sec_vibrator.ko` + `dc_vibrator.ko` を `adsp_factory_dlkm.ko` より先に読み込み）。
   - パッケージされる**すべての `.ko`** に対して [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) を [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) 照合で実行（正確な `modules.load` 順でシンボルと CRC を検査）し、非 KMI シンボルが 1 つでも混入した場合は即座にビルドを失敗させます。
   - **`aosp`** ブランチでは、[`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) を `vendor_boot` ramdisk に組み込みます（`ext4`/`f2fs`/`erofs`、AVB なし）。
6. **直接フラッシュ可能な TWRP ZIP（`boot.img` + `vendor_boot.img` + `dtbo.img`）：**
   - Rust 製の `a52boot` ツール + `detzip.py` を使用し、決定論的に再現可能なフラッシュ用 TWRP ZIP と `SHA256SUMS` を `out-aurora/` に出力します。

---

## 6. `oneui` と `aosp` の正確な差分（わずか 11 ファイル！）

| ファイル | `aosp` ブランチでの変更内容（**Axion Android 16** および **LineageOS 24** で検証済み） |
| --- | --- |
| [`build.sh`](../build.sh) | デフォルトの `FLAVOR` を `oneui` から `aosp` に変更。 |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | LineageOS/AOSP の UDFPS センサーが期待する `fod_pressed` sysfs + `sysfs_notify()` を公開。 |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | `SPONGE_EVENT_TYPE_SINGLE_TAP` の**場合のみ** `KEY_BLACK_UI_GESTURE`（`0x1c7`）を発行し、AOSP/Axion でロック解除中に指紋エリアをタップした際の不要なバイブレーションを解消。 |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | `ss_panel_off_post()` で `vdd->finger_mask` と `finger_mask_bl_level` をリセットし、画面オフ時に HBM が張り付いたままにならないように修正。 |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | `support_dex_mode;` を削除して AOSP 上で `sec_touchpad`（`INPUT_PROP_POINTER`）が登録されないようにし、起動直後のロック画面にマウスポインタが出る問題を解消（DeX 用に `oneui` では維持）。 |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | AOSP 向けに 80 ms の WALT `input_boost`（シルバー `1152000` / ゴールド `1228800`）と中立的な `policy4`/`policy7` の `walt/boost = 0` を有効化（One UI では代わりに Samsung の Touch Booster を使用）。 |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) を同梱し、`androidboot.verifiedbootstate=orange` を設定して `/debug_ramdisk/adb_debug.prop`（`ro.bpf.kver_override=6.12.97`）が読み込まれるようにし、LineageOS 24 の `netd1shot-fail` を修正。 |

### 両ブランチ（`oneui` & `aosp`）共通の改善点
- **統一された厳格 `android16-6.12` GKI KMI：** すべてのベンダーモジュールが `gki/aarch64/abi.stg` に対する `check-kmi-modules.py` の検査を通過し、サードパーティ製 `AnyKernel3` GKI イメージ（Google GKI、WildKernels、KernelSU-Next、SUSFS）をそのままドロップイン使用可能（詳細はセクション 13 を参照）。
- **`exfat_aurora.ko`：** ディレクトリ先読み + `blk_start_plug` を備えたアウトオブツリー KMI クリーン exFAT ドライバ。`first_stage_init` 時に組み込みの未パッチ GKI `exfat` を置き換えるため、サードパーティ製 GKI イメージを使用しても One UI・AOSP の両方で SD カードのフォルダ一覧表示が高速なまま維持されます。
- **`/chosen/bootargs` → `/firmware/android` ミラーリング（`a52sxq_dsp_boot.ko`）：** サードパーティ製 GKI イメージが `COMMAND_LINE_SIZE=2048` で `/proc/cmdline` を切り捨てた場合でも、`ro.boot.em.model`、`ro.boot.rp`、`ro.boot.bootloader`、および WPSS Wi-Fi ファームウェア選択を復元します。
- **モデム SSR QRTR ioctl（[`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)）：** `qcom,yupik-modem-pas` に対して KMI エクスポート済みの `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` を用いて Samsung の `IPC_SUB_IOCTL_SUBSYS_GET_RESTART`（`0x8024c800`）を実装し、One UI で Format Data / CSC プリコンフィグ後の初回起動時に発生する `RADIO_UNAVAILABLE`（IMEI／ベースバンド消失）を修正します。
- **5 GHz Wi-Fi 国コードフォールバック（`qcacld-3.0`）：** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) と [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) が未対応の国コード（`SY` など）を `AE` へフォールバックし、5 GHz Wi-Fi が有効なまま保たれるようにします。
- **5 GHz Wi-Fi + モバイルホットスポット同時利用（`qcacld-3.0`）：** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) が Samsung ベンダー `WCNSS_qcom_cfg.ini` の `skip_6g_and_indoor_freq_scan=1` を無効化（`skip_6g_and_indoor_freq = false`）し、[`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) が非 DBS の WCN6750 で同時パッシブ滞留時間（110 ms）を維持することで、モバイルホットスポット（SoftAP）有効時でも 5 GHz 屋内/DFS Wi-Fi ネットワークを表示・接続・高速利用できるようにします。
- **Synaptics S3908 VBUS 充電ノイズ除去：** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` により `sec_input_vbus_bind_ops()` 経由で `DC_ENABLE_CHARGER_CONNECTED` を連動させ、充電中のゴーストタッチ（`nlvl=255`）を解消します。
- **`CONFIG_THERMAL_STATISTICS=y`** を `vendor/a73xq_gki.fragment` で有効化（Thermal HAL / `dumpsys thermalservice` 向け統計情報）。
- **標準サーマルゾーン（`ap-therm`、`pa-therm`、`wf-therm`）** を [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) 内に直接登録（DTS の pinctrl 競合ゼロ、One UI sysfs 無改変）。
- **VoIP `VOIP_MAX_Q_LEN`** を [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) に適用（`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`、`.periods_min = 2`、通話ごとの動的割り当て）。
- **USB/MTP/ADB（`a52sxq_usb_glue`）：** `dwc3-msm` はケーブル接続時（`EXTCON_USB=true`）に動的に `/sys/class/udc/a600000.dwc3` を作成します。ケーブル未接続時に `/sys/class/udc` が空なのは正常な動作です。
- **KernelSU（LKM）：** `Image` が無改変の GKI 6.12.97 であるため、そのままクリーンに動作します。

---

## 7. ゼロからのビルド方法（ローカルまたは GitHub Actions）

### ホスト環境の前提条件（Ubuntu 24.04 x86_64）
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
必要なツールチェイン：
- **AOSP Clang `clang-r536225`** *（`build.config.constants` と一致する公式 `android16-6.12` ツールチェイン）* + **`bindgen 0.69.5`**
- **Rust `1.82.0`**（ターゲット `aarch64-unknown-linux-musl` + `rust-src` を含む）
- **`pahole >= 1.28`**

*（最も簡単な近道：リポジトリをフォークして GitHub Actions で [`.github/workflows/build.yml`](../.github/workflows/build.yml) を実行してください。すべてのツールチェインを自動取得し、各ステージをキャッシュし、厳格な KMI 監査を実行した上で、フラッシュ可能な TWRP ZIP を **GitHub Releases**、**GitHub Actions Artifacts**、および **Gofile** へ自動公開します。）*

### ローカルビルドコマンド
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# フルビルド + TWRP ZIP（AOSP または One UI）：
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# 単一ステージの高速インクリメンタル再ビルド + ZIP 再パッケージ（例：power、touch、audio）：
./build.sh power zip
```

---

## 8. 実機デバッグチェックリスト（Termux + Root）

| 症状 | Termux コマンド（`su`） | 確認ポイント |
| --- | --- | --- |
| **ドライバ失敗 / 起動問題** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | `probe failed`、`-ENOENT`（ファームウェア不足）、`Unknown symbol`、`Call trace` を確認。 |
| **マウスポインタ / タッチ異常** | `su -c 'getevent -lp'` | `INPUT_PROP_POINTER`（例：`sec_touchpad`）や `REL_X`/`BTN_MOUSE` を持つデバイスを確認。 |
| **バッテリー / サーマル** | `su -c 'dumpsys battery; dumpsys thermalservice'` | 温度（`AP`、`PA`、`BAT`）、`capacity`、`status` を確認。 |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | USB 接続時に `a600000.dwc3` と `mtp,adb` が表示されること。 |
| **サードパーティ GKI の bootargs / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | `exfat_aurora` が読み込まれており、`/firmware/android` に `em.model`、`rp`、`bootloader` がミラーリングされていること。 |
| **WALT タッチブースト調整** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | 再コンパイルなしでタッチブーストをライブ検証。 |
| **カメラ / センサー / オーディオ** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | 6 個のカメラ（`0..4, 54`）、33 個のセンサー + UDFPS、および `lahaina-yupikidp-snd-card` を確認。 |

ここまでで全体マップ（**QCM6490/ACK ベース → 最小限のコアパッチ → 14 ステージ `build.sh` → DTS + 5.4→6.12 ブリッジ → One UI vs AOSP → 実機デバッグ**）を押さえたので、ここからは Linux 6.12 ブリングアップのあらゆるレイヤーを真に習得するための**低レベルエンジニアリング機構**へ踏み込みます。

---

## 9. Galaxy A73 5G の起動解剖（ABL → Linux 6.12 → Android）

**電源ボタンを押してから最初の数秒間に何が起きているか**を理解することこそ、当てずっぽうの作業と本物のカーネルエンジニアリングを分ける境界線です。

```mermaid
flowchart TD
    A["1. Samsung ABL (ブートローダー)"] --> B["boot.img を読み込み (Image + オフセット 0x28 の PROCA マジック)"]
    A --> C["vendor_boot.img を読み込み (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["dtbo.img を読み込み (board-id で一致した a73xq-realboot-dtbo.dtbo)"]
    B --> E["2. ABL が DTBO を DTB に適用 (libufdt) し、cmdline を連結"]
    C --> E
    D --> E
    E --> F["3. Linux 6.12 Image へジャンプ (クリーン GKI またはサードパーティ AnyKernel3)"]
    F --> G["4. First-Stage Init (ramdisk モジュール、exfat_aurora.ko、fstab.qcom を読み込み)"]
    G --> H["5. a52sxq_dsp_boot が /chosen/bootargs を /firmware/android へミラーリングし、/data をマウント (ICE 生鍵)"]
    H --> I["6. Second-Stage Init (techpack/*.ko を読み込み + DT から ro.boot.* を読み取り)"]
    I --> J["7. Android HAL、SurfaceFlinger、Zygote -> ホーム画面"]
```

### これがないと 5.4 世代 Samsung 端末で Linux 6.12 が起動しない「5 つの秘訣」
これらは [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) および ramdisk 内の `modules.options` で設定されています：

| 設定 | 場所 | 必須である理由 |
| --- | --- | --- |
| **PROCA マジック（オフセット `0x28` に `0xecefecef`）** | 生の `Image` ヘッダ（`PROCA_MAGIC=1`） | Samsung の ABL は ARM64 カーネルヘッダ内のこの 4 バイトを検査します。これがないと起動を拒否または失敗する場合があります。 |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options`（`SHM_BRIDGE_OFF=1`） | 5.4 世代の TrustZone（TZ）ファームウェアは 6.12 の SHM Bridge を実装していません。有効のままにすると TZ SCM エラー／パニックを引き起こします。 |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options`（`ICE_RAW=1`） | **`/data` にとって致命的に重要！** 5.4 ファームウェアは 6.12 の HWKM ではなく生の ICE（Inline Crypto Engine）鍵を期待します。これがないと `/data` の復号・マウントに失敗します。 |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | ADSP の起動が完了するまでオーディオ／ADSP ドライバのプローブ（`qcom,msm-audio-apr`、`q6core-audio`、`adsp-loader`）を保留し、起動時の競合状態を防ぎます。 |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options`（`GPU_BUSY_UP=75`） | Adreno 642L GPU のクロックアップしきい値をチューニングします。 |

### `first-stage.py` が Ramdisk のモジュール読み込み順を構築する仕組み
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) は、`vendor_boot` ramdisk に入れるべき `.ko` モジュールを自動解決します：
1. Qualcomm 公式の Lahaina リスト（`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`）をベースにします。
2. Snapdragon 888 専用モジュール（`SM8350_ONLY`：`gcc-sm8350.ko`、`dispcc-sm8350.ko`、`pinctrl-lahaina.ko`、`qnoc-lahaina.ko` など）を除外します。
3. USB（`dwc3-msm.ko`、`phy-msm-snps-hs.ko`、`phy-msm-ssusb-qmp.ko`）、PMIC ボタン／GPIO（`pinctrl-spmi-gpio.ko`、`qcom-pon.ko`、`pm8941-pwrkey.ko`）、および `exfat_aurora.ko`（`sdfat.ko` より前に配置）を追加します。
4. `modules.dep` を再帰的にたどり、`modules.load` が**常に依存先モジュールを依存元より先に読み込む**ようにします。

---

## 10. 実践 C コード例：5.4 ドライバを手動で Linux 6.12 へ移植する

Samsung/Qualcomm ドライバの移植中に繰り返し遭遇する、実際の **移植前（Linux 5.4）** と **移植後（Linux 6.12）** のパターンです：

### 1) `remove()` の戻り値が `void` に変更
```c
/* 移植前 (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* 移植後 (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) 第 2 引数がなくなった `i2c_driver.probe`
```c
/* 移植前 (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* 移植後 (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` と `strscpy()`
```c
/* 移植前 (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* 移植後 (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) トリップポイントなしサーマルゾーンの登録（[`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) からの実例）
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

### 5) アウトオブツリーモジュールでの `Unknown symbol` 解消（`KBUILD_EXTRA_SYMBOLS`）
`techpack/samsung/power/` 内のモジュールが `sec_core.ko` や `qcom-soc` からエクスポートされたシンボルを呼び出す場合、`modpost` はそれらのシンボル CRC を必要とします。そのため [`build.sh`](../build.sh) では以下のように渡しています：
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **ヒント：** `dmesg` に `Unknown symbol foo (err -2)` が出てモジュールの読み込みに失敗した場合は、次の 3 点を確認してください：(1) 提供元モジュールが `modules.load` の**より前**に記載されていること、(2) `foo` が同じ `Module.symvers` ビルドから `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` でエクスポートされていること、(3) サードパーティ製 GKI イメージを対象とする場合、`foo` が一致する CRC で [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) に存在すること。

---

## 11. カーネルパニックの読み方と該当 C ソース行の特定方法

カーネルがクラッシュし、`dmesg` や `/sys/fs/pstore/console-ramoops-0` に以下のように出力された場合：
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
**strip されていない**（デバッグシンボル付きの）バイナリを使って、**正確な C ファイルと行番号**を特定します：
```bash
# コアカーネル（vmlinux）内のクラッシュの場合：
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# .ko モジュール内のクラッシュの場合（out/modules の strip 済みではなく、未 strip の .ko を使用）：
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### よく遭遇する `dmesg` エラーコードの解読：
- **`-ENOENT (-2)`：** ファームウェアファイルの不足（cmdline の `firmware_class.path` と `/vendor/firmware*` を確認）またはカーネルシンボルの不足（`Unknown symbol`）。
- **`-ENOTTY (-25)`：** 未サポートの ioctl（例：Samsung RILD が `af_qrtr.c` に `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` を必要とした理由）。
- **`-ENODEV (-19)` / `-EINVAL (-22)`：** DTS プロパティの不足または範囲外の値。
- **`-EBUSY (-16)`：** リソース競合（例：2 つのドライバが同じ GPIO/pinctrl を要求している、または UDC が使用中）。
- **`-EPROBE_DEFER (-517)`：** ドライバが別のプロバイダ（クロック、レギュレータ、IIO、バス）の初期化待ち状態。永遠に保留されたままの場合は `cat /sys/kernel/debug/devices_deferred` を確認してください！

---

## 12. 長期メンテナンス：Aurora Kernel を維持し続けるための運用

### 新しい Kconfig オプションを安全に追加する
1. コア GKI オプション（例：`CONFIG_THERMAL_STATISTICS=y`）の場合は、[`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) に追加します。
2. SM7325 SoC モジュールオプションの場合は、[`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) に追加します。
3. ビルド前に設定マージのドライランを実行します：
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. GitHub Actions では、`arch/arm64/configs/` 配下へのあらゆる編集によって `aurora-base` キャッシュキーが自動的にローテーションされ、クリーンな GKI 再ビルドが実行されます。

### `oneui` と `aosp` を手間なく同期し続ける
- 共通のカーネル／ドライバ修正は **`oneui`** 上でクリーンかつ焦点を絞ったコミットとして作成します。
- `git cherry-pick <hash>` で **`aosp`** へ移植します（ブランチ間の差分はセクション 6 の 11 ファイルのみに保ちます）。
- ドキュメントのみのコミット（`README.md`、`docs/`）では、CI のビルド時間を無駄に消費しないようコミットタイトルに `[skip ci]` を含めます。

---

## 13. 厳格な `android16-6.12` GKI KMI エンジニアリング（サードパーティ製 AnyKernel3 サポート）

**Aurora Kernel v1.9** 以降、**`oneui`** と **`aosp`** の両ブランチは **100% 厳格な `android16-6.12` KMI 互換性**（`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`）で統一されました。これは、`vendor_boot.img` 内のすべてのベンダー `.ko` が Google の凍結済み `android16-6.12` ABI からエクスポートされたシンボルのみをインポートしていることを意味し、ユーザーは公式 Google GKI、**WildKernels**、**KernelSU-Next**、または **SUSFS** の `AnyKernel3.zip` / `Image` ビルドを `Unknown symbol` エラーなしで直接 `boot.img` へフラッシュできます。

### Aurora が機能退行ゼロで 100% KMI クリーンを達成した方法

1. **ツールチェインと CRC の完全整合：**
   - 公式の `android16-6.12` **`clang-r536225`** を使用し、**`KBUILD_GENDWARFKSYMS_STABLE=1`** と **`-D__ANDROID_COMMON_KERNEL__`** を渡し、[`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py) で `Module.symvers` の CRC を検証します。
   - `a73xq_gki.fragment` で `CONFIG_RUST_INLINE_HELPERS` を無効化し、`rustup` の Rust 1.82.0（LLVM 19.1.1）が LLVM 19.1.1 ビットコードを LLVM 19.0.1 `clang-r536225` へ渡すのではなく `.o` を直接出力するようにします（以前はこれが `__ashmem_init` を誤コンパイルし、起動 0.43 秒でパニックを引き起こしていました）。

2. **`techpack/` 全体からすべての `__symbol_get()` / `__symbol_put()` 呼び出しを排除：**
   - 厳格な GKI カーネルでは `__symbol_get` / `__symbol_put` が削除されています。Aurora はモジュール間フックをすべて直接プッシュ登録、または arm64 セーフな weak データ初期化ポインタ（`R_AARCH64_ABS64`）に置き換えました：
     - `msm_drm` ↔ `dev_ril_bridge`：`msm_drm` が `ss_a52_drb_set_registrar()` をエクスポートし、`dev_ril_bridge_init()` が `register_dev_ril_bridge_event_notifier` をプッシュ登録。
     - `sec_common_fn` ↔ `vbus_notifier`：`sec_common_fn` が `sec_input_vbus_bind_ops()` をエクスポートし、`vbus_notifier_init()` が VBUS ノティファイア ops をプッシュ登録（充電ノイズ除去モードを維持）。
     - `adsp_factory_dlkm` ↔ `sec_vibrator`：直接バインディングのため、`adsp_factory_dlkm.ko` の直前に `sec_vibrator.ko` + `dc_vibrator.ko` を読み込み。
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`：weak な `R_AARCH64_ABS64` ポインタ経由で `sched_set_boost()` をバインド（`sched-walt.ko` は first-stage シード内で先に読み込み済み）。

3. **7 モジュールに残っていた全 15 個の非 KMI シンボルを置換：**
   - `msm_kgsl.ko`：`filp_open`/`kernel_read`/`kernel_write` の代わりに、KMI エクスポート済みの `kernfs_find_and_get()` + `sysfs_ops` を用いて devfreq の `governor`/`available_governors` にアクセス。
   - `adsp_factory_dlkm.ko`：`compat612.h` 内で KMI エクスポート済みの `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` を用いて `filp_open`/`vfs_read`/`vfs_write` を実装（`MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` を併用）。
   - `a52sxq_bwcompat.ko`、`a52sxq_dsp_boot.ko`、`a52sxq_vrr_state.ko`：`kernfs_get()` と `kobject_get_unless_zero()` をインライン化し、`device_reprobe()` を KMI エクスポート済みの `device_release_driver()` + `device_attach()` に置換。
   - `sdfat.ko`：`vfs_parse_fs_param_source()` をインライン化し、`put_fs_context()` / `module_put()` + `init_fs_context` 経由で対象 `fs_context` を構築。
   - `platform_dlkm.ko`：`snd_power_ref`/`unref`/`get_state` を用いて `snd_power_wait()` をインライン化。

4. **2048 バイトのサードパーティ製 GKI イメージ向け Bootargs ミラーリング（[`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)）：**
   - Samsung ABL は DTB／ベンダー cmdline の後ろに約 2.6 KiB の `androidboot.*` パラメータを追加します（合計約 3.6 KiB）。標準的なサードパーティ製 GKI イメージは `COMMAND_LINE_SIZE=2048` を使用しているため `/proc/cmdline` が途中で切り捨てられ、`ro.boot.em.model`、`ro.boot.rp`（`wifi_firmware.rc` が WPSS Wi-Fi ファームウェア選択に使用）、および `ro.boot.bootloader`（`sm7325-common` libinit が A52s へフォールバックしてしまう原因）が失われます。
   - `a52sxq_dsp_boot.ko` は `first_stage_init` 中に切り捨てられていないライブデバイスツリーの `/chosen/bootargs` を読み取り、KMI エクスポート済みの OF API（`of_chosen`、`of_find_node_opts_by_path`、`of_get_property`、`of_get_child_by_name`、`of_add_property`）を使ってすべての `androidboot.<key>=<val>` を `/firmware/android/<key>` へミラーリングします。これにより second-stage `init` がすべての `ro.boot.*` プロパティをクリーンに設定できます。

5. **アウトオブツリー KMI クリーン exFAT（`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)）：**
   - Aurora のパッチ済み `fs/exfat`（`exfat_dir_readahead` + `blk_start_plug`）を KMI クリーンなベンダーモジュールとしてパッケージ化し、`first_stage_init` で `sdfat.ko` より先に読み込みます。
   - `module_init()` 時に組み込みの未パッチ GKI `exfat` ファイルシステムを登録解除し、自身を `exfat` として登録します（衝突を避けるため専用の SLUB キャッシュ名を使用）。これにより、サードパーティ製 AnyKernel3 GKI イメージ上でも SD カードの高速なディレクトリ閲覧が保証されます。

6. **自動化された CI およびパッケージング監査（[`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)）：**
   - `package-zip.sh` および GitHub Actions 内で自動実行され、パッケージされるすべての `.ko` を正確な `modules.load` 順で [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) に対して監査します。

### サードパーティ製 AnyKernel3 GKI 互換性マトリクス
| 対象 | ステータス | 備考 |
| --- | --- | --- |
| **`aosp`（Android 16 / 17）** | **安定（Stable）** | サードパーティ製 `android16-6.12` GKI イメージ（例：AnyKernel3 経由の `android16-6.12 KMI 7`）で検証済み。 |
| **`oneui`（One UI 9）** | **検証済み（Verified）** | Aurora 自身の `boot.img` とサードパーティ製 `android16-6.12` AnyKernel3 GKI イメージの両方で動作。 |
| **`oneui`（One UI 8）** | **Aurora `boot.img` を維持** | One UI 8 では Aurora 自身の `oneui` ビルドがクリーンに動作しますが、サードパーティ製 AnyKernel3 GKI イメージはブートアニメーションで停止します。 |
| **非凍結 LTS / 他のメジャーバージョン** | **非対応（Unsupported）** | 非凍結 LTS ビルド（例：`6.12.117 LTS`）や別メジャーバージョン（例：`6.18-android17`）は、`first_stage_init` 中に `module_layout` / KMI シンボル CRC が破損します。 |

このエンドツーエンドのエンジニアリングハンドブックがあれば、誰でも Galaxy A73 5G 上の Linux 6.12 を完全に独立して理解し、デバッグし、発展させることができます！

---

## 14. Samsung One UI（8 & 9）と生体認証が Linux 6.12 GKI で安定動作する仕組み

カーネル開発者からよく寄せられる質問に、*「出荷時が Linux 5.4 でプロプライエタリな vendor blob を使っている端末で、なぜ Samsung One UI や Knox/システムサービス、光学式画面内指紋認証が Linux 6.12 上で安定動作するのか？」* というものがあります。

### 1. オープンソース GPL の Samsung カーネルドライバ vs. クローズドな Userspace Blob
- **Samsung のカーネルドライバはクローズドではない：** GPLv2 に基づき、Samsung はカーネル側ドライバの全 C ソースコードを `opensource.samsung.com` で公開しています。Aurora はビルド済み `.ko` バイナリを一切使わず、全ドライバ（`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`）を Linux 5.4 から Linux 6.12 API へ C コードで移植（`symbol_get()` 不使用・厳格 KMI 準拠）し、`vendor_boot.img` 内の out-of-tree モジュールとしてビルドしています。
- **クローズドな HAL がそのまま動く理由：** `/vendor/lib64/*` の HAL は **userspace**、ファームウェアは **コプロセッサ**、Trusted App（Keymaster / Gatekeeper / 生体認証）は **TrustZone** 上で動作し、カーネルとは **`/sys`・`/dev`・`ioctl` ABI** のみで通信します。5.4 と同一の sysfs ノードと ioctl を維持することで、One UI 8 / 9 がネイティブに安定動作します。

### 2. One UI フレームワーク互換モジュール（`techpack/samsung/oneui/`）
`first_stage_init` で依存順にロードされます（`aosp` ビルドでは `ONEUI_ONLY` モジュールを自動スキップ）：
- **`freecess.ko`**（One UI バックグラウンド凍結）、**`sdp_dek.ko`**（`vold` 用 Knox SDP）、**`sec_argos.ko`**、**`input_booster.ko`**、**`cpufreq_limit.ko`**（SSRM/HyPer の `-ERANGE` を防ぐ `gpu_max_clock` 近似周波数マッチ付き）、**`a52sxq_vrr_state.ko`**（120 Hz VRR）、**`sec-battery.ko`**（`s2mu106` + `sm5451`）、**`ufs_sec_sysfs.ko`**、**`blk_sec_stats.ko`**、**`exfat_aurora.ko` / `sdfat.ko`**、**`hid-samsung.ko`**。

### 3. 光学式指紋認証と 5.4 TrustZone ブリッジ
工場出荷時の TZ ファームウェアに一切手を触れず、4 つの層を連携させています：
1. **旧 TZ / TEE ブリッジ（`techpack/secure/`）：** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`**（旧 ION バッファ要求を Linux 6.12 DMA-BUF ヒープへ変換）+ `qcom_scm a52_no_shm_bridge=1`。
2. **センサー + Samsung Sysfs：** `fingerprint.ko`（Goodix GW9558X）+ `fingerprint_sysfs.ko`（`/sys/class/fingerprint/*`）。
3. **ディスプレイ HBM 同期（`techpack/display/`）：** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` により全 4 種の AMOLED パネルで光学式 UDFPS の高輝度モードを制御。
4. **UFS インライン暗号化（`ICE_RAW=1`）：** `qcom_ice a52_no_hwkm=1` と `ufshcd_crypto_qti a52_raw_keys=1` により `/data` の FBE 復号を維持。

### 4. Samsung ブートローダ・RIL・メモリ固有の対策
- **`COMMAND_LINE_SIZE=4096`** + `/chosen/bootargs` → `/firmware/android` ミラーリング（`a52sxq_dsp_boot.ko`）、**PROCA ヘッダマジック（`0xecefecef`）**、QRTR **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`**（One UI 初回起動時の IMEI 修正）、およびネイティブ **Linux 6.12 Multi-zRAM + Writeback**（GKI 6.12 `zsmalloc.ko` + `zram.ko`）。

---

## 15. クレジットと謝辞（`a52s` / `a52sxq` および SM7325 基盤）

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G（`a52sxq`）の Linux 6.12 ブリングアップ基盤およびすべての `a52*` / `a52sxq*` コンポーネント。
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP カーネルおよび UDFPS/HBM 対応。
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 リファレンス。
- [**@utkustnr**](https://github.com/utkustnr) — MCK リファレンス。
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA。
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel の Galaxy A73 5G（`a73xq`）移植、厳格な GKI KMI 対応およびメンテナンス。
