#!/usr/bin/env python3
"""Prepare an out-of-tree, strict-GKI-KMI-safe copy of drivers/block/zram as zram.ko
with automatic Multi-zRAM (lz4 primary + zstd secondary) activation on disksize
init and a 9-minute freezable background huge/idle recompression loop.

Works out-of-the-box on both One UI and AOSP (even without KernelSU or userspace
scripts, and even when paired with 3rd-party AnyKernel3 android16-6.12 GKI Images),
while remaining 100% compatible with Android 16/17 mmd or custom zRAM modules.
"""
import glob
import os
import shutil
import sys


def patch_once(path, old, new):
    with open(path, "r") as f:
        text = f.read()
    count = text.count(old)
    assert count == 1, f"{os.path.basename(path)}: expected 1 match, got {count} for:\n{old}"
    with open(path, "w") as f:
        f.write(text.replace(old, new, 1))


def main():
    src_dir, dst_dir, kbuild_src = sys.argv[1], sys.argv[2], sys.argv[3]
    if os.path.exists(dst_dir):
        shutil.rmtree(dst_dir)
    os.makedirs(dst_dir)

    for ext in ("*.c", "*.h"):
        for p in glob.glob(os.path.join(src_dir, ext)):
            shutil.copy2(p, dst_dir)
    shutil.copy2(kbuild_src, os.path.join(dst_dir, "Kbuild"))

    # 1. zram_drv.h: add freezable background recompression work fields to struct zram
    drv_h = os.path.join(dst_dir, "zram_drv.h")
    patch_once(
        drv_h,
        "#include <linux/zsmalloc.h>\n",
        "#include <linux/workqueue.h>\n#include <linux/zsmalloc.h>\n",
    )
    patch_once(
        drv_h,
        "\tatomic_t pp_in_progress;\n};\n",
        "\tatomic_t pp_in_progress;\n"
        "#ifdef CONFIG_ZRAM_MULTI_COMP\n"
        "\tstruct delayed_work aurora_recomp_work;\n"
        "\tbool aurora_idle_primed;\n"
        "#endif\n"
        "};\n",
    )

    # 2. zram_drv.c:
    #    - 9-minute freezable power-efficient recompression worker (huge + idle -> zstd)
    #    - cancel worker cleanly in zram_reset_device() before init_lock write-lock
    #    - auto-register zstd secondary compressor in disksize_store() when unset
    #    - initialize delayed_work in zram_add()
    drv_c = os.path.join(dst_dir, "zram_drv.c")
    patch_once(
        drv_c,
        "static void zram_reset_device(struct zram *zram)\n"
        "{\n"
        "\tdown_write(&zram->init_lock);\n",
        "#ifdef CONFIG_ZRAM_MULTI_COMP\n"
        "static void aurora_zram_recomp_work_fn(struct work_struct *work)\n"
        "{\n"
        "\tstruct zram *zram = container_of(to_delayed_work(work),\n"
        "\t\t\t\t\t struct zram, aurora_recomp_work);\n"
        "\tstruct device *dev = disk_to_dev(zram->disk);\n"
        "\tchar cmd_huge[] = \"type=huge\";\n"
        "\tchar cmd_idle[] = \"type=idle\";\n"
        "\tchar cmd_all[] = \"all\";\n"
        "\n"
        "\tif (!READ_ONCE(zram->disksize) ||\n"
        "\t    READ_ONCE(zram->num_active_comps) <= ZRAM_SECONDARY_COMP)\n"
        "\t\treturn;\n"
        "\n"
        "\trecompress_store(dev, NULL, cmd_huge, sizeof(cmd_huge) - 1);\n"
        "\tif (zram->aurora_idle_primed)\n"
        "\t\trecompress_store(dev, NULL, cmd_idle, sizeof(cmd_idle) - 1);\n"
        "\n"
        "\tidle_store(dev, NULL, cmd_all, sizeof(cmd_all) - 1);\n"
        "\tzram->aurora_idle_primed = true;\n"
        "\n"
        "\tqueue_delayed_work(system_freezable_power_efficient_wq,\n"
        "\t\t\t   &zram->aurora_recomp_work, 540 * HZ);\n"
        "}\n"
        "#endif\n\n"
        "static void zram_reset_device(struct zram *zram)\n"
        "{\n"
        "#ifdef CONFIG_ZRAM_MULTI_COMP\n"
        "\tcancel_delayed_work_sync(&zram->aurora_recomp_work);\n"
        "\tzram->aurora_idle_primed = false;\n"
        "#endif\n"
        "\tdown_write(&zram->init_lock);\n",
    )

    patch_once(
        drv_c,
        "\tzram_prefetch_cache_init(zram);\n\n"
        "\tfor (prio = 0; prio < ZRAM_MAX_COMPS; prio++) {\n",
        "\tzram_prefetch_cache_init(zram);\n\n"
        "#if defined(CONFIG_ZRAM_MULTI_COMP) && IS_ENABLED(CONFIG_ZRAM_BACKEND_ZSTD)\n"
        "\tif (!zram->comp_algs[ZRAM_SECONDARY_COMP] &&\n"
        "\t    zram->comp_algs[ZRAM_PRIMARY_COMP] &&\n"
        "\t    strcmp(zram->comp_algs[ZRAM_PRIMARY_COMP], \"zstd\") != 0) {\n"
        "\t\tchar *sec_alg = kstrdup(\"zstd\", GFP_KERNEL);\n"
        "\n"
        "\t\tif (sec_alg) {\n"
        "\t\t\tcomp_algorithm_set(zram, ZRAM_SECONDARY_COMP, sec_alg);\n"
        "\t\t\tpr_info(\"%s: aurora auto-enabled Multi-zRAM secondary zstd compressor\\n\",\n"
        "\t\t\t\tzram->disk->disk_name);\n"
        "\t\t}\n"
        "\t}\n"
        "#endif\n\n"
        "\tfor (prio = 0; prio < ZRAM_MAX_COMPS; prio++) {\n",
    )

    patch_once(
        drv_c,
        "\tzram->disksize = disksize;\n"
        "\tset_capacity_and_notify(zram->disk, zram->disksize >> SECTOR_SHIFT);\n"
        "\tup_write(&zram->init_lock);\n"
        "\n"
        "\treturn len;\n",
        "\tzram->disksize = disksize;\n"
        "\tset_capacity_and_notify(zram->disk, zram->disksize >> SECTOR_SHIFT);\n"
        "\tup_write(&zram->init_lock);\n"
        "\n"
        "#ifdef CONFIG_ZRAM_MULTI_COMP\n"
        "\tif (zram->num_active_comps > ZRAM_SECONDARY_COMP) {\n"
        "\t\tzram->aurora_idle_primed = false;\n"
        "\t\tqueue_delayed_work(system_freezable_power_efficient_wq,\n"
        "\t\t\t\t   &zram->aurora_recomp_work, 90 * HZ);\n"
        "\t}\n"
        "#endif\n"
        "\n"
        "\treturn len;\n",
    )

    patch_once(
        drv_c,
        "\tinit_rwsem(&zram->init_lock);\n",
        "\tinit_rwsem(&zram->init_lock);\n"
        "#ifdef CONFIG_ZRAM_MULTI_COMP\n"
        "\tINIT_DELAYED_WORK(&zram->aurora_recomp_work, aurora_zram_recomp_work_fn);\n"
        "#endif\n",
    )

    print(f"Prepared KMI-safe Aurora Auto-Multi-zRAM sources in {dst_dir}")


if __name__ == "__main__":
    main()
