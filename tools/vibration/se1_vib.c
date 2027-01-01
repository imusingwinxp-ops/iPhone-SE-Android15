// SPDX-License-Identifier: GPL-2.0 OR MIT
/*
 * iPhone SE (2016) vibration motor, as one module for a kernel that has no PWM
 * support and a device tree that does not describe the motor.
 *
 * The motor hangs on channel 1 of the A9's S5L8920X PWM block (AP GPIO 112).
 * Registers, pin, frequency and duty cycle limits are those of the OrchardLinux
 * drivers and device tree (linux#798, sevi361), measured on both SE versions:
 * iOS drives the motor at 50 %, and below 40 % it does not always start.
 *
 * To user space it is a force-feedback input device. Android uses it with
 * "settings put system vibrate_input_devices 1".
 */
#include <linux/bits.h>
#include <linux/hrtimer.h>
#include <linux/input.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/pinctrl/machine.h>
#include <linux/platform_device.h>
#include <linux/pm_domain.h>
#include <linux/pm_runtime.h>
#include <linux/spinlock.h>

#define PWM_BASE	0x20a118000UL
#define PWM_CH		1
#define PWM_HIGH	(0x00 + PWM_CH * 8)
#define PWM_LOW		(0x04 + PWM_CH * 8)
#define PWM_CTRL	(0x18 + PWM_CH * 4)
#define  PWM_ENABLE	BIT(0)
#define  PWM_UPDATE	BIT(1)
#define  PWM_OUTPUT	BIT(14)

/* 24 MHz reference clock, 32 kHz output */
#define PERIOD		750
#define DUTY_MIN	300	/* 40 % */
#define DUTY_MAX	375	/* 50 % */

/* A shorter pulse would end before the motor turns */
#define MIN_MS		35
/* The motor stops by itself after this, whatever asked for it */
#define MAX_MS		10000

static unsigned long base = PWM_BASE;
module_param(base, ulong, 0400);
static bool bare;		/* for tests without the hardware */
module_param(bare, bool, 0400);

struct se1_vib {
	void __iomem *regs;
	spinlock_t lock;
	struct hrtimer stop;
	ktime_t since;
	bool on;
};

static void vib_off(struct se1_vib *v)
{
	writel(PWM_OUTPUT, v->regs + PWM_CTRL);		/* output held low */
	v->on = false;
}

static enum hrtimer_restart vib_stop(struct hrtimer *t)
{
	struct se1_vib *v = container_of(t, struct se1_vib, stop);
	unsigned long flags;

	spin_lock_irqsave(&v->lock, flags);
	vib_off(v);
	spin_unlock_irqrestore(&v->lock, flags);
	return HRTIMER_NORESTART;
}

static int vib_play(struct input_dev *input, void *data, struct ff_effect *effect)
{
	struct se1_vib *v = input_get_drvdata(input);
	u32 level = max_t(u32, effect->u.rumble.strong_magnitude,
			  effect->u.rumble.weak_magnitude);
	unsigned long flags;
	u32 high;
	s64 ran;

	spin_lock_irqsave(&v->lock, flags);
	if (level) {
		high = DUTY_MIN + (DUTY_MAX - DUTY_MIN) * level / 0xffff;
		writel(high, v->regs + PWM_HIGH);
		writel(PERIOD - high, v->regs + PWM_LOW);
		writel(PWM_ENABLE | PWM_UPDATE | PWM_OUTPUT, v->regs + PWM_CTRL);
		if (!v->on)
			v->since = ktime_get();
		v->on = true;
		hrtimer_start(&v->stop, ms_to_ktime(MAX_MS), HRTIMER_MODE_REL);
	} else if (v->on) {
		ran = ktime_ms_delta(ktime_get(), v->since);
		hrtimer_start(&v->stop, ms_to_ktime(ran < MIN_MS ? MIN_MS - ran : 0),
			      HRTIMER_MODE_REL);
	}
	spin_unlock_irqrestore(&v->lock, flags);
	return 0;
}

static void vib_shutdown(struct platform_device *pdev)
{
	struct se1_vib *v = platform_get_drvdata(pdev);

	hrtimer_cancel(&v->stop);
	vib_off(v);
}

static int vib_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct input_dev *input;
	struct se1_vib *v;
	int ret;

	v = devm_kzalloc(dev, sizeof(*v), GFP_KERNEL);
	if (!v)
		return -ENOMEM;
	spin_lock_init(&v->lock);
	hrtimer_setup(&v->stop, vib_stop, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	platform_set_drvdata(pdev, v);

	/* powered from here on: an effect can start where nothing may sleep */
	ret = devm_pm_runtime_enable(dev);
	if (!ret)
		ret = pm_runtime_resume_and_get(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no power\n");

	v->regs = devm_ioremap(dev, base, 0x1000);
	if (!v->regs)
		return -ENOMEM;
	vib_off(v);

	input = devm_input_allocate_device(dev);
	if (!input)
		return -ENOMEM;
	input->name = "iPhone SE vibration motor";
	input->id.bustype = BUS_HOST;
	input_set_drvdata(input, v);
	input_set_capability(input, EV_FF, FF_RUMBLE);
	ret = input_ff_create_memless(input, NULL, vib_play);
	if (!ret)
		ret = input_register_device(input);
	return ret ? dev_err_probe(dev, ret, "no input device\n") : 0;
}

static struct platform_driver vib_driver = {
	.driver = { .name = "se1-vib" },
	.probe = vib_probe,
	.shutdown = vib_shutdown,
};

static const struct pinctrl_map vib_pins[] = {
	PIN_MAP_MUX_GROUP_DEFAULT("se1-vib", "20f100000.pinctrl", "PIN112", "periph1"),
};

static int __init vib_init(void)
{
	struct of_phandle_args pd = { };
	struct platform_device *pdev;
	int ret;

	/* a device tree that has the motor also has drivers for it */
	if (!bare && of_find_compatible_node(NULL, NULL, "pwm-vibrator"))
		return -EBUSY;
	ret = platform_driver_register(&vib_driver);
	if (ret)
		return ret;
	pdev = platform_device_alloc("se1-vib", PLATFORM_DEVID_NONE);
	if (!pdev) {
		ret = -ENOMEM;
		goto err_driver;
	}
	if (!bare) {
		ret = pinctrl_register_mappings(vib_pins, ARRAY_SIZE(vib_pins));
		if (ret)
			goto err_dev;
		pd.np = of_find_node_by_name(NULL, "power-controller");
		while (pd.np) {
			const char *label;

			if (!of_property_read_string(pd.np, "label", &label) && !strcmp(label, "pwm0"))
				break;
			pd.np = of_find_node_by_name(pd.np, "power-controller");
		}
		if (!pd.np) {
			ret = -ENODEV;
			goto err_dev;
		}
		ret = of_genpd_add_device(&pd, &pdev->dev);
		if (ret)
			goto err_dev;
	}
	ret = platform_device_add(pdev);
	if (ret)
		goto err_dev;
	if (!pdev->dev.driver)
		pr_err("se1-vib: did not start\n");
	else
		pr_info("se1-vib: ready\n");
	return 0;

err_dev:
	platform_device_put(pdev);
err_driver:
	platform_driver_unregister(&vib_driver);
	pr_err("se1-vib: %d\n", ret);
	return ret;
}
module_init(vib_init);
/* no exit: it stays until the next restart */

MODULE_DESCRIPTION("iPhone SE vibration motor");
MODULE_LICENSE("Dual MIT/GPL");
