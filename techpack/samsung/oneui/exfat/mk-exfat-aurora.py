#!/usr/bin/env python3
"""Prepare an out-of-tree, strict-GKI-KMI-safe copy of fs/exfat as exfat_aurora.ko.

Replaces the built-in unpatched GKI exfat filesystem at module_init() time so
the directory readahead + blk_start_plug speedup works even when the user
flashes a 3rd-party AnyKernel3 android16-6.12 GKI Image.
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

    # 1. dir.c: sb_find_get_block() (__find_get_block) is not in GKI abi.stg;
    #    sb_getblk() uses bdev_getblk() which IS exported in android16-6.12 KMI.
    patch_once(
        os.path.join(dst_dir, "dir.c"),
        "\tbh = sb_find_get_block(sb, sec);\n",
        "\tbh = sb_getblk(sb, sec);\n",
    )

    # 2. cache.c: avoid SLUB sysfs cache-name collision with built-in exfat
    patch_once(
        os.path.join(dst_dir, "cache.c"),
        'exfat_cachep = kmem_cache_create("exfat_cache",',
        'exfat_cachep = kmem_cache_create("exfat_aurora_cache",',
    )

    # 3. file.c: drop non-KMI mnt_idmapping exports (from_vfsuid/from_vfsgid/
    #    vfsgid_in_group_p); exfat_aurora omits FS_ALLOW_IDMAP so idmap is always
    #    &nop_mnt_idmap (same as Android vold mounts).
    file_c = os.path.join(dst_dir, "file.c")
    patch_once(
        file_c,
        "\t\tif (vfsgid_in_group_p(i_gid_into_vfsgid(idmap, inode)))\n",
        "\t\tif (in_group_p(inode->i_gid))\n",
    )
    patch_once(
        file_c,
        "\tif (((attr->ia_valid & ATTR_UID) &&\n"
        "\t      (!uid_eq(from_vfsuid(idmap, i_user_ns(inode), attr->ia_vfsuid),\n"
        "\t       sbi->options.fs_uid))) ||\n"
        "\t    ((attr->ia_valid & ATTR_GID) &&\n"
        "\t      (!gid_eq(from_vfsgid(idmap, i_user_ns(inode), attr->ia_vfsgid),\n"
        "\t       sbi->options.fs_gid))) ||\n",
        "\tif (((attr->ia_valid & ATTR_UID) &&\n"
        "\t      (!vfsuid_eq_kuid(attr->ia_vfsuid, sbi->options.fs_uid))) ||\n"
        "\t    ((attr->ia_valid & ATTR_GID) &&\n"
        "\t      (!vfsgid_eq_kgid(attr->ia_vfsgid, sbi->options.fs_gid))) ||\n",
    )

    # 4. super.c:
    #    - replace non-KMI bdev_freeze/bdev_thaw with sync_filesystem()
    #    - replace non-KMI fs_param_is_s32 with local kstrtoint() parser
    #    - drop FS_ALLOW_IDMAP (matches file.c above)
    #    - rename slab cache to exfat_aurora_inode_cache
    #    - unregister built-in exfat on init before registering our patched exfat
    super_c = os.path.join(dst_dir, "super.c")
    patch_once(
        super_c,
        "\tcase EXFAT_GOING_DOWN_DEFAULT:\n"
        "\tcase EXFAT_GOING_DOWN_FULLSYNC:\n"
        "\t\tret = bdev_freeze(sb->s_bdev);\n"
        "\t\tif (ret)\n"
        "\t\t\treturn ret;\n"
        "\t\tbdev_thaw(sb->s_bdev);\n"
        "\t\tset_bit(EXFAT_FLAGS_SHUTDOWN, &sbi->s_exfat_flags);\n"
        "\t\tbreak;\n",
        "\tcase EXFAT_GOING_DOWN_DEFAULT:\n"
        "\tcase EXFAT_GOING_DOWN_FULLSYNC:\n"
        "\t\tret = sync_filesystem(sb);\n"
        "\t\tif (ret)\n"
        "\t\t\treturn ret;\n"
        "\t\tset_bit(EXFAT_FLAGS_SHUTDOWN, &sbi->s_exfat_flags);\n"
        "\t\tbreak;\n",
    )
    patch_once(
        super_c,
        "static const struct fs_parameter_spec exfat_parameters[] = {\n",
        "static int exfat_param_is_s32(struct p_log *log,\n"
        "\t\t\t      const struct fs_parameter_spec *p,\n"
        "\t\t\t      struct fs_parameter *param,\n"
        "\t\t\t      struct fs_parse_result *result)\n"
        "{\n"
        "\tif (param->type != fs_value_is_string)\n"
        "\t\treturn -EINVAL;\n"
        "\tif (!*param->string && (p->flags & fs_param_can_be_empty))\n"
        "\t\treturn 0;\n"
        "\tif (kstrtoint(param->string, 0, &result->int_32) < 0)\n"
        "\t\treturn -EINVAL;\n"
        "\treturn 0;\n"
        "}\n\n"
        "static const struct fs_parameter_spec exfat_parameters[] = {\n",
    )
    patch_once(
        super_c,
        '\tfsparam_s32("time_offset",\t\tOpt_time_offset),\n',
        '\t__fsparam(exfat_param_is_s32, "time_offset", Opt_time_offset, 0, NULL),\n',
    )
    patch_once(
        super_c,
        "\t.fs_flags\t\t= FS_REQUIRES_DEV | FS_ALLOW_IDMAP,\n",
        "\t.fs_flags\t\t= FS_REQUIRES_DEV,\n",
    )
    patch_once(
        super_c,
        'static int __init init_exfat_fs(void)\n'
        '{\n'
        '\tint err;\n'
        '\n'
        '\terr = exfat_cache_init();\n'
        '\tif (err)\n'
        '\t\treturn err;\n'
        '\n'
        '\texfat_inode_cachep = kmem_cache_create("exfat_inode_cache",\n'
        '\t\t\tsizeof(struct exfat_inode_info),\n'
        '\t\t\t0, SLAB_RECLAIM_ACCOUNT,\n'
        '\t\t\texfat_inode_init_once);\n'
        '\tif (!exfat_inode_cachep) {\n'
        '\t\terr = -ENOMEM;\n'
        '\t\tgoto shutdown_cache;\n'
        '\t}\n'
        '\n'
        '\terr = register_filesystem(&exfat_fs_type);\n'
        '\tif (err)\n'
        '\t\tgoto destroy_cache;\n'
        '\n'
        '\treturn 0;\n'
        '\n'
        'destroy_cache:\n'
        '\tkmem_cache_destroy(exfat_inode_cachep);\n'
        'shutdown_cache:\n'
        '\texfat_cache_shutdown();\n'
        '\treturn err;\n'
        '}\n'
        '\n'
        'static void __exit exit_exfat_fs(void)\n'
        '{\n'
        '\t/*\n'
        '\t * Make sure all delayed rcu free inodes are flushed before we\n'
        '\t * destroy cache.\n'
        '\t */\n'
        '\trcu_barrier();\n'
        '\tkmem_cache_destroy(exfat_inode_cachep);\n'
        '\tunregister_filesystem(&exfat_fs_type);\n'
        '\texfat_cache_shutdown();\n'
        '}\n',
        'static struct file_system_type *replaced_exfat_fs;\n'
        '\n'
        'static int __init init_exfat_fs(void)\n'
        '{\n'
        '\tint err;\n'
        '\n'
        '\terr = exfat_cache_init();\n'
        '\tif (err)\n'
        '\t\treturn err;\n'
        '\n'
        '\texfat_inode_cachep = kmem_cache_create("exfat_aurora_inode_cache",\n'
        '\t\t\tsizeof(struct exfat_inode_info),\n'
        '\t\t\t0, SLAB_RECLAIM_ACCOUNT,\n'
        '\t\t\texfat_inode_init_once);\n'
        '\tif (!exfat_inode_cachep) {\n'
        '\t\terr = -ENOMEM;\n'
        '\t\tgoto shutdown_cache;\n'
        '\t}\n'
        '\n'
        '\treplaced_exfat_fs = get_fs_type("exfat");\n'
        '\tif (replaced_exfat_fs) {\n'
        '\t\terr = unregister_filesystem(replaced_exfat_fs);\n'
        '\t\tmodule_put(replaced_exfat_fs->owner);\n'
        '\t\tif (err) {\n'
        '\t\t\tpr_warn("exfat_aurora: could not unregister built-in exfat (%d)\\n", err);\n'
        '\t\t\treplaced_exfat_fs = NULL;\n'
        '\t\t\tgoto destroy_cache;\n'
        '\t\t}\n'
        '\t\tpr_info("exfat_aurora: replaced built-in exfat with directory-readahead exfat\\n");\n'
        '\t}\n'
        '\n'
        '\terr = register_filesystem(&exfat_fs_type);\n'
        '\tif (err) {\n'
        '\t\tif (replaced_exfat_fs)\n'
        '\t\t\tregister_filesystem(replaced_exfat_fs);\n'
        '\t\tgoto destroy_cache;\n'
        '\t}\n'
        '\n'
        '\treturn 0;\n'
        '\n'
        'destroy_cache:\n'
        '\tkmem_cache_destroy(exfat_inode_cachep);\n'
        'shutdown_cache:\n'
        '\texfat_cache_shutdown();\n'
        '\treturn err;\n'
        '}\n'
        '\n'
        'static void __exit exit_exfat_fs(void)\n'
        '{\n'
        '\tunregister_filesystem(&exfat_fs_type);\n'
        '\tif (replaced_exfat_fs)\n'
        '\t\tregister_filesystem(replaced_exfat_fs);\n'
        '\t/*\n'
        '\t * Make sure all delayed rcu free inodes are flushed before we\n'
        '\t * destroy cache.\n'
        '\t */\n'
        '\trcu_barrier();\n'
        '\tkmem_cache_destroy(exfat_inode_cachep);\n'
        '\texfat_cache_shutdown();\n'
        '}\n',
    )
    patch_once(
        super_c,
        'MODULE_ALIAS_FS("exfat");\n'
        'MODULE_LICENSE("GPL");\n',
        'MODULE_ALIAS_FS("exfat");\n'
        'MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver);\n'
        'MODULE_LICENSE("GPL");\n',
    )

    print(f"Prepared KMI-safe exfat_aurora sources in {dst_dir}")


if __name__ == "__main__":
    main()
