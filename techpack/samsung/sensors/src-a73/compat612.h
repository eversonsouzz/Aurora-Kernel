/* a52sxq 6.12 port shims for Samsung's 5.4 adsp_factory sources (force-included by Kbuild). */
#ifndef A52_ADSP_FACTORY_COMPAT612_H
#define A52_ADSP_FACTORY_COMPAT612_H
#include <linux/cred.h>
#include <linux/fcntl.h>
#include <linux/fs.h>
#include <linux/mount.h>
#include <linux/namei.h>
#include <linux/uio.h>
#include <linux/rtc.h>
#include <linux/timekeeping.h>
#include <linux/string.h>
/*
 * Strict android16-6.12 GKI KMI: filp_open(), kernel_read(), and kernel_write() are
 * trimmed from abi.stg, while kern_path/kern_path_create/vfs_create/vfs_truncate/
 * dentry_open/vfs_iter_read/vfs_iter_write/iov_iter_kvec/filp_close are exported KMI.
 */
typedef int mm_segment_t;
#define KERNEL_DS 0
#define get_fs() (0)
#define set_fs(x) ((void)(x))

static inline struct file *a73_kmi_filp_open(const char *path, int flags, umode_t mode)
{
	struct path p;
	struct file *f;
	int err;

	err = kern_path(path, LOOKUP_FOLLOW, &p);
	if (!err) {
		if (flags & O_TRUNC)
			vfs_truncate(&p, 0);
		f = dentry_open(&p, flags & ~(O_CREAT | O_EXCL | O_TRUNC), current_cred());
		path_put(&p);
		return f;
	}
	if (err == -ENOENT && (flags & O_CREAT)) {
		struct path parent;
		struct dentry *dentry;

		dentry = kern_path_create(AT_FDCWD, path, &parent, 0);
		if (IS_ERR(dentry))
			return ERR_CAST(dentry);
		err = vfs_create(mnt_idmap(parent.mnt), d_inode(parent.dentry),
				 dentry, mode, true);
		if (!err) {
			struct path target = { .mnt = parent.mnt, .dentry = dentry };

			f = dentry_open(&target, flags & ~(O_CREAT | O_EXCL | O_TRUNC),
					current_cred());
		} else {
			f = ERR_PTR(err);
		}
		done_path_create(&parent, dentry);
		return f;
	}
	return ERR_PTR(err);
}

static inline ssize_t a73_kmi_vfs_read(struct file *file, void *buf, size_t count, loff_t *pos)
{
	struct kvec iov = { .iov_base = buf, .iov_len = count };
	struct iov_iter iter;

	iov_iter_kvec(&iter, ITER_DEST, &iov, 1, count);
	return vfs_iter_read(file, &iter, pos, 0);
}

static inline ssize_t a73_kmi_vfs_write(struct file *file, const void *buf, size_t count, loff_t *pos)
{
	struct kvec iov = { .iov_base = (void *)buf, .iov_len = count };
	struct iov_iter iter;

	iov_iter_kvec(&iter, ITER_SOURCE, &iov, 1, count);
	return vfs_iter_write(file, &iter, pos, 0);
}

#define filp_open(path, flags, mode) a73_kmi_filp_open(path, flags, mode)
#define vfs_read(f, buf, n, pos) a73_kmi_vfs_read(f, (void *)(buf), n, pos)
#define vfs_write(f, buf, n, pos) a73_kmi_vfs_write(f, (const void *)(buf), n, pos)
/* y2038 time API */
#define timespec timespec64
#define getnstimeofday(ts) ktime_get_real_ts64(ts)
#define rtc_time_to_tm(t, tm) rtc_time64_to_tm(t, tm)
#ifndef strlcpy
#define strlcpy(d, s, n) strscpy(d, s, n)
#endif
/*
 * One module instead of built-in objects: every file's initcall becomes a52_init_<file>() /
 * a52_exit_<file>(), called by main.c in the 5.4 link order (Kbuild passes -DA52_OBJ=<file>).
 */
#include <linux/module.h>
#include <linux/init.h>
#ifdef A52_OBJ
#define A52_CAT_(a, b) a##b
#define A52_CAT(a, b) A52_CAT_(a, b)
#undef module_init
#undef module_exit
#undef subsys_initcall
#define module_init(fn) int __init A52_CAT(a52_init_, A52_OBJ)(void) { return fn(); }
#define module_exit(fn) void __exit A52_CAT(a52_exit_, A52_OBJ)(void) { fn(); }
#define subsys_initcall(fn) module_init(fn)
#endif
#endif
