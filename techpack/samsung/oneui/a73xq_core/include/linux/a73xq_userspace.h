/* SPDX-License-Identifier: GPL-2.0 */
/*
 * a73xq: which userspace runs on this kernel.
 *
 * The 6.12 drivers were ported from the LineageOS/IchthysOS 5.4 tree, which changed Samsung
 * behaviour for AOSP userspace in a handful of places. One UI (stock Samsung vendor + framework)
 * needs the stock behaviour there. Where a driver cannot tell from what userspace does, it asks
 * this switch (module a73xq.ko, drivers612/samsung-oneui/a73xq_core):
 *
 *   kernel command line   a73xq.userspace=samsung|aosp|auto      (One UI zips: samsung)
 *   runtime               /sys/module/a73xq/parameters/userspace  (rw, same words)
 *
 * Drivers bind to it LATE and SOFT: a73xq_userspace_is_samsung() looks the getter up with
 * symbol_get() on use, so a driver neither depends on a73xq.ko in modules.dep nor cares about
 * load order, and with no a73xq.ko loaded everything behaves as before (AOSP variant).
 * drivers612/SPEC/05-lineage-vs-stock-5.4-diffs.md lists every behaviour that hangs off it.
 */
#ifndef _LINUX_A73XQ_USERSPACE_H
#define _LINUX_A73XQ_USERSPACE_H

#include <linux/compiler.h>
#include <linux/module.h>
#include <linux/notifier.h>
#include <linux/types.h>

enum a73xq_userspace {
	A73XQ_US_AUTO = 0,	/* setting only: resolve from hints, AOSP until one arrives */
	A73XQ_US_AOSP = 1,	/* LineageOS, IchthysOS: open HALs, AOSP framework */
	A73XQ_US_SAMSUNG = 2,	/* One UI: stock Samsung vendor + framework */
};

/* Effective value: A73XQ_US_AOSP or A73XQ_US_SAMSUNG, never AUTO. Any context. */
int a73xq_userspace_get(void);
/*
 * A driver saw userspace do something only one of the two does (example: a non-zero
 * mask_brightness write with no 0 before it = One UI framework). Only used while the setting is
 * auto; an explicit command line / sysfs setting always wins. Process context.
 */
void a73xq_userspace_hint(int us, const char *why);
/* Blocking chain, called with the new effective value on every change. */
int a73xq_userspace_register_notifier(struct notifier_block *nb);
int a73xq_userspace_unregister_notifier(struct notifier_block *nb);

#ifndef A73XQ_CORE_ITSELF
extern int a73xq_userspace_get(void) __weak;
/*
 * Soft weak binding for consumers (KMI-safe, no __symbol_get). Address taken only in a
 * non-const static data initializer (R_AARCH64_ABS64) and read via READ_ONCE to avoid GOT
 * relocations on arm64. Resolves to NULL when a73xq.ko is absent.
 */
static inline bool a73xq_userspace_is_samsung(void)
{
	static int (*a73xq_us_get)(void) = a73xq_userspace_get;
	int (*get)(void) = READ_ONCE(a73xq_us_get);

	if (unlikely(!get))
		return false;	/* a73xq.ko not loaded: AOSP variant */
	return get() == A73XQ_US_SAMSUNG;
}
#endif

#endif
