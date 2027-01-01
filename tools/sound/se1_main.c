// SPDX-License-Identifier: GPL-2.0-only
/*
 * iPhone SE (2016) loudspeaker for a kernel that was built without the DMA
 * engine and without simple-audio-card. Everything that is missing is linked
 * into this one module, so the running kernel stays as it is:
 *
 *   dmaengine, virt-dma, of-dma, apple-sio-dma   moves the samples
 *   pcm_dmaengine, soc-generic-dmaengine-pcm     ALSA on top of it
 *   s8000-mca                                    again, now with DMA
 *   simple-card, simple-card-utils               the sound card itself
 *
 * The kernel's own s8000-mca was built without DMA and cannot play, so it is
 * taken off the speaker port first. Only the speaker is touched: the headset
 * port and its card are left alone.
 */
#include <linux/device.h>
#include <linux/i2c.h>
#include <linux/init.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>

int se1_init_dma_channel_table_init(void);
int se1_init_dma_bus_init(void);
int se1_init_sio_dma_driver_init(void);
int se1_init_s8000_mca_driver_init(void);
int se1_init_simple_card_init(void);

static struct device *se1_dev(const struct bus_type *bus, struct device_node *np)
{
	return np ? bus_find_device_by_of_node(bus, np) : NULL;
}

static int __init se1_sound_init(void)
{
	struct device_node *card, *cpu, *codec, *other;
	struct device *dcard, *dmca, *damp, *dother;
	int ret = -ENODEV;

	card = of_find_node_by_path("/sound-speaker");
	cpu = card ? of_get_child_by_name(card, "simple-audio-card,cpu") : NULL;
	codec = card ? of_get_child_by_name(card, "simple-audio-card,codec") : NULL;
	dcard = se1_dev(&platform_bus_type, card);
	dmca = se1_dev(&platform_bus_type, cpu ? of_parse_phandle(cpu, "sound-dai", 0) : NULL);
	damp = se1_dev(&i2c_bus_type, codec ? of_parse_phandle(codec, "sound-dai", 0) : NULL);
	if (!dcard || !dmca || !damp) {
		pr_err("se1-sound: not found: card %d, port %d, amplifier %d\n",
		       !!dcard, !!dmca, !!damp);
		return ret;
	}
	pr_info("se1-sound: %s (%s), %s (%s)\n", dev_name(dmca),
		dmca->driver ? dmca->driver->name : "no driver", dev_name(damp),
		damp->driver ? damp->driver->name : "no driver");

	/* leave the headset card alone */
	other = of_find_node_by_path("/sound-headset");
	dother = se1_dev(&platform_bus_type, other);
	if (dother && !dother->driver)
		device_set_driver_override(dother, "se1-not-yet");

	/* the amplifier uses the port's clock, so it goes first and comes back last */
	device_release_driver(dcard);
	device_release_driver(damp);
	device_release_driver(dmca);
	ret = device_set_driver_override(dmca, "se1-s8000-mca");
	if (!ret)
		ret = device_set_driver_override(dcard, "se1-simple-card");
	if (ret)
		return ret;

	ret = se1_init_dma_channel_table_init() ?: se1_init_dma_bus_init();
	if (!ret)
		ret = se1_init_sio_dma_driver_init();
	if (!ret)
		ret = se1_init_s8000_mca_driver_init();
	if (!ret)
		ret = se1_init_simple_card_init();
	if (ret) {
		/* something above may be registered already: stay loaded */
		pr_err("se1-sound: start failed: %d\n", ret);
		return 0;
	}
	ret = device_attach(damp);
	pr_info("se1-sound: port %s, amplifier %s (%d)\n",
		dmca->driver ? "ready" : "WAITING", damp->driver ? "ready" : "WAITING", ret);
	return 0;
}
module_init(se1_sound_init);
/* no exit: it stays until the next restart */

MODULE_DESCRIPTION("iPhone SE loudspeaker, all missing parts in one module");
MODULE_LICENSE("GPL");
