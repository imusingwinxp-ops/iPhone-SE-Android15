// SPDX-License-Identifier: GPL-2.0 OR MIT
/*
 * Switching the iPhone SE (2016) off.
 *
 * Nothing in this kernel can tell the phone's power chip (Dialog D2255,
 * "antigua") to cut the power, so a shutdown ended with the screen lit. The
 * registers and their order are those of iOS 15.8.8's AppleD2255PMU
 * (_shutdownGated), and are the D2365's in drivers/power/reset except for the
 * number of event registers and their masks.
 *
 * iOS does not switch off with power connected, it restarts. That would end in
 * an iOS that cannot start here, so this waits, dark, until the cable is out.
 *
 * Android's init writes its request ("shutdown,userrequested") to the "arm"
 * parameter when a shutdown starts. If init does not reach the end by itself,
 * which it does not always when its own files come over USB, a kernel thread
 * finishes the job.
 */
#include <linux/atomic.h>
#include <linux/backlight.h>
#include <linux/completion.h>
#include <linux/delay.h>
#include <linux/i2c.h>
#include <linux/kthread.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/power_supply.h>
#include <linux/reboot.h>
#include <linux/regmap.h>
#include <linux/sched.h>
#include <linux/string.h>
#include <linux/suspend.h>
#include <linux/workqueue.h>

#define EVENTS		0x0140	/* cleared by reading them */
#define EVENT_MASK	0x01c0
#define EVENT_COUNT	25
#define STANDBY		0x0400	/* bit 0: cut the power */
#define RTC_CONTROL	0x0500	/* 1: no alarm */
#define BOOT_STAGE	0x5001
#define BOOT_ERROR	0x5003
#define BOOT_FLAGS	0x500f
#define BOOT_KEEP	0x27
#define PINS		21
#define PIN(n)		((n) < 17 ? 0x900 + 2 * (n) : 0x8c0 + 6 * (n))
#define PIN_SIMPLE	0x3f	/* up to this, bit 0 is "may wake" */

/* iOS's list: a 0 may switch the phone on again (buttons, power) */
static const u8 off_mask[EVENT_COUNT] = {
	0xff, 0xff, 0xfe, 0xff, 0xff, 0xf0, 0xff, 0xff, 0xff,
	0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
	0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
};

static unsigned int patience = 15;
module_param(patience, uint, 0600);
MODULE_PARM_DESC(patience, "seconds that Android gets to end its shutdown by itself");

static struct regmap *map;
static struct power_supply *usb;
static struct i2c_client *chip;
static struct sys_off_handler *h_prepare, *h_off;
static atomic_t armed = ATOMIC_INIT(0), sequence = ATOMIC_INIT(0);
static struct task_struct *owner;
static DECLARE_COMPLETION(synced);

#define say(fmt, ...) pr_warn("se1: off: " fmt, ##__VA_ARGS__)

static void dark(void)
{
#if IS_ENABLED(CONFIG_BACKLIGHT_CLASS_DEVICE)
	struct backlight_device *bl = backlight_device_get_by_type(BACKLIGHT_PLATFORM);

	if (!bl)
		bl = backlight_device_get_by_type(BACKLIGHT_RAW);
	if (!bl)
		bl = backlight_device_get_by_name("20e200080.backlight");
	if (bl) {
		backlight_disable(bl);
		put_device(&bl->dev);
	}
#endif
}

static int plugged(void)
{
	union power_supply_propval v;
	int ret = power_supply_get_property(usb, POWER_SUPPLY_PROP_ONLINE, &v);

	return ret ?: !!v.intval;
}

/* Not known is not "unplugged" */
static void wait_for_unplug(void)
{
	int out = 0, told = 0;

	while (out < 3) {
		out = plugged() == 0 ? out + 1 : 0;
		if (!out && !told++)
			say("power is connected (%d): off once it is not\n", plugged());
		msleep(300);
	}
}

/* Everything up to the last write can still be given up */
static int cut_power(void)
{
	u8 events[EVENT_COUNT];
	unsigned int v;
	int i, ret;

	if (atomic_cmpxchg(&sequence, 0, 1))
		return -EBUSY;
	ret = regmap_bulk_read(map, EVENTS, events, EVENT_COUNT);
	if (!ret)
		ret = regmap_bulk_write(map, EVENT_MASK, off_mask, EVENT_COUNT);
	if (!ret)
		ret = regmap_write(map, RTC_CONTROL, 1);
	if (!ret)
		ret = regmap_write(map, BOOT_STAGE, 0);
	if (!ret)
		ret = regmap_write(map, BOOT_ERROR, 0);
	if (!ret)
		ret = regmap_read(map, BOOT_FLAGS, &v);
	if (!ret)
		ret = regmap_write(map, BOOT_FLAGS, v & BOOT_KEEP);
	for (i = 0; !ret && i < PINS; i++) {
		ret = regmap_read(map, PIN(i), &v);
		if (!ret && v <= PIN_SIMPLE && (v & 1))
			ret = regmap_write(map, PIN(i), v & ~1);
	}
	if (!ret)
		ret = regmap_bulk_read(map, EVENTS, events, EVENT_COUNT);
	if (!ret)
		ret = regmap_read(map, STANDBY, &v);
	if (ret) {
		say("the power chip does not answer (%d), nothing cut\n", ret);
		return ret;
	}
	say("cutting the power\n");
	ret = regmap_write(map, STANDBY, v | 1);
	msleep(2000);
	say("still on (%d)\n", ret);
	return ret;
}

static int off_prepare(struct sys_off_data *data)
{
	cut_power();
	return NOTIFY_DONE;
}

/* Also what makes the kernel accept a request to power off */
static int off_final(struct sys_off_data *data)
{
	return NOTIFY_DONE;
}

/* If the kernel's own shutdown gets stuck in some driver */
static int off_guard(void *unused)
{
	ssleep(10);
	if (!atomic_read(&sequence)) {
		say("the drivers did not stop in time\n");
		cut_power();
	}
	return 0;
}

static bool take_over(void)
{
	return !cmpxchg(&owner, NULL, current);
}

static void finish(const char *who)
{
	say("shutting down (%s)\n", who);
	dark();
	wait_for_unplug();
	kthread_run(off_guard, NULL, "se1-off-guard");
}

/* The kernel was asked to power off: first thing it does, all drivers still work */
static int on_reboot(struct notifier_block *nb, unsigned long action, void *data)
{
	if (action != SYS_POWER_OFF)
		return NOTIFY_DONE;
	if (take_over())
		finish("Android");
	else if (owner != current)
		for (;;)	/* the other one is switching the phone off */
			ssleep(60);
	return NOTIFY_DONE;
}

static struct notifier_block reboot_nb = { .notifier_call = on_reboot, .priority = INT_MAX };

static void sync_files(struct work_struct *work)
{
	ksys_sync_helper();
	complete(&synced);
}
static DECLARE_WORK(sync_work, sync_files);

static int finisher(void *unused)
{
	/* "Shutting down..." is over after a few seconds, then there is only text */
	ssleep(4);
	dark();
	ssleep(patience > 4 ? patience - 4 : 0);
	if (READ_ONCE(owner))
		return 0;
	/* Android has saved its files by now. Once more, if the disk still answers */
	schedule_work(&sync_work);
	if (!wait_for_completion_timeout(&synced, 10 * HZ))
		say("the disk does not answer any more\n");
	if (take_over()) {
		finish("Android did not get to the end");
		kernel_power_off();
	}
	return 0;
}

static int arm_set(const char *val, const struct kernel_param *kp)
{
	if (!map || strncmp(val, "shutdown", 8))
		return 0;
	if (!atomic_cmpxchg(&armed, 0, 1)) {
		say("Android shuts down: %.40s\n", val);
		kthread_run(finisher, NULL, "se1-off");
	}
	return 0;
}

static int arm_get(char *buf, const struct kernel_param *kp)
{
	return sysfs_emit(buf, "%d\n", atomic_read(&armed));
}

static const struct kernel_param_ops arm_ops = { .set = arm_set, .get = arm_get };
module_param_cb(arm, &arm_ops, NULL, 0600);

/* Reads only, and not the event registers, which reading would clear */
static int look(void)
{
	static const u16 regs[] = { STANDBY, RTC_CONTROL, BOOT_STAGE, BOOT_ERROR, BOOT_FLAGS, 0x5018 };
	u8 mask[EVENT_COUNT], pins[PINS];
	unsigned int v, r[ARRAY_SIZE(regs)];
	int i, ret = regmap_bulk_read(map, EVENT_MASK, mask, EVENT_COUNT);

	for (i = 0; !ret && i < ARRAY_SIZE(regs); i++)
		ret = regmap_read(map, regs[i], &r[i]);
	for (i = 0; !ret && i < PINS; i++) {
		ret = regmap_read(map, PIN(i), &v);
		pins[i] = v;
	}
	if (ret)
		return ret;
	say("chip: mask %*phN standby %02x clock %02x boot %02x %02x %02x %02x pins %*phN\n",
	    EVENT_COUNT, mask, r[0], r[1], r[2], r[3], r[4], r[5], PINS, pins);
	return r[0] & 1 ? -EBUSY : 0;
}

#ifdef SE1_OFF_TEST
#include "test.h"
#else
static int find_chip(void)
{
	struct device_node *np = of_find_compatible_node(NULL, NULL, "apple,antigua-pmic");

	if (!np)
		return -ENODEV;
	chip = of_find_i2c_device_by_node(np);
	of_node_put(np);
	map = chip ? dev_get_regmap(&chip->dev, NULL) : NULL;
	return map ? 0 : -ENODEV;
}
#endif

static int __init se1_off_init(void)
{
	int ret = find_chip();

	if (!ret) {
		usb = power_supply_get_by_name("usb");
		ret = usb ? plugged() : -ENODEV;
		ret = ret < 0 ? ret : look();
	}
	if (ret)
		goto fail;
	h_prepare = register_sys_off_handler(SYS_OFF_MODE_POWER_OFF_PREPARE, SYS_OFF_PRIO_DEFAULT, off_prepare, NULL);
	h_off = register_sys_off_handler(SYS_OFF_MODE_POWER_OFF, SYS_OFF_PRIO_DEFAULT, off_final, NULL);
	if (IS_ERR(h_prepare) || IS_ERR(h_off)) {
		ret = -ENOMEM;
		if (!IS_ERR(h_prepare))
			unregister_sys_off_handler(h_prepare);
		if (!IS_ERR(h_off))
			unregister_sys_off_handler(h_off);
		goto fail;
	}
	register_reboot_notifier(&reboot_nb);
	say("ready\n");
	return 0;
fail:
	say("not available (%d)\n", ret);
	map = NULL;
	if (usb)
		power_supply_put(usb);
	if (chip)
		put_device(&chip->dev);
	return ret;
}
module_init(se1_off_init);	/* no exit: it stays until the phone is off */

MODULE_DESCRIPTION("iPhone SE (2016) power off");
MODULE_LICENSE("Dual MIT/GPL");
