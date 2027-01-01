// SPDX-License-Identifier: GPL-2.0-only
/*
 * iPhone SE (2016) sound for a kernel that was built without the DMA engine
 * and without simple-audio-card. Everything that is missing is linked into
 * this one module, so the running kernel stays as it is:
 *
 *   dmaengine, virt-dma, of-dma, apple-sio-dma   moves the samples
 *   pcm_dmaengine, soc-generic-dmaengine-pcm     ALSA on top of it
 *   s8000-mca                                    again, now with DMA
 *   simple-card, simple-card-utils               the sound cards themselves
 *
 * The kernel's own s8000-mca was built without DMA and cannot play, so it is
 * taken off the sound ports first. Two cards: the loudspeaker (MCA2 and the
 * CS35L21, card 0) and the headphone jack (MCA0 and the CS42L71, card 1).
 * The speaker does not depend on the headphones: if anything about them is
 * missing, the speaker still starts.
 */
#include <linux/device.h>
#include <linux/i2c.h>
#include <linux/init.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/spi/spi.h>

static bool headphones = true;
module_param(headphones, bool, 0444);
MODULE_PARM_DESC(headphones, "also start the headphone jack");

int se1_init_dma_channel_table_init(void);
int se1_init_dma_bus_init(void);
int se1_init_sio_dma_driver_init(void);
int se1_init_s8000_mca_driver_init(void);
int se1_init_simple_card_init(void);

struct se1_card {
	const char *path;
	const struct bus_type *bus;	/* of the codec or amplifier */
	struct device *card, *port, *codec;
};

static struct se1_card spk = { "/sound-speaker", &i2c_bus_type };
static struct se1_card hp = { "/sound-headset", &spi_bus_type };

static struct device *se1_dai_dev(const struct bus_type *bus, struct device_node *card,
				  const char *link)
{
	struct device_node *np = of_get_child_by_name(card, link);

	np = np ? of_parse_phandle(np, "sound-dai", 0) : NULL;
	return np ? bus_find_device_by_of_node(bus, np) : NULL;
}

static bool se1_find(struct se1_card *c)
{
	struct device_node *np = of_find_node_by_path(c->path);

	if (!np)
		return false;
	c->card = bus_find_device_by_of_node(&platform_bus_type, np);
	c->port = se1_dai_dev(&platform_bus_type, np, "simple-audio-card,cpu");
	c->codec = se1_dai_dev(c->bus, np, "simple-audio-card,codec");
	if (c->card && c->port && c->codec) {
		pr_info("se1-sound: %s: %s (%s), %s (%s)\n", c->path, dev_name(c->port),
			c->port->driver ? c->port->driver->name : "no driver", dev_name(c->codec),
			c->codec->driver ? c->codec->driver->name : "no driver");
		return true;
	}
	pr_err("se1-sound: %s: not found: card %d, port %d, codec %d\n", c->path,
	       !!c->card, !!c->port, !!c->codec);
	return false;
}

/* The codec uses the port's clock, so it goes first and comes back last */
static int se1_take(struct se1_card *c)
{
	device_release_driver(c->card);
	device_release_driver(c->codec);
	device_release_driver(c->port);
	return device_set_driver_override(c->port, "se1-s8000-mca") ?:
	       device_set_driver_override(c->card, "se1-simple-card");
}

static void se1_attach(struct se1_card *c)
{
	int ret = device_attach(c->codec);

	pr_info("se1-sound: %s: port %s, codec %s (%d)\n", c->path,
		c->port->driver ? "ready" : "WAITING", c->codec->driver ? "ready" : "WAITING", ret);
}

static int __init se1_sound_init(void)
{
	bool have_hp;
	int ret;

	if (!se1_find(&spk))
		return -ENODEV;
	have_hp = se1_find(&hp) && headphones;

	ret = se1_take(&spk);
	if (ret)
		return ret;
	if (have_hp && se1_take(&hp)) {
		pr_err("se1-sound: no headphones\n");
		have_hp = false;
	}
	if (!have_hp && hp.card && !hp.card->driver)
		device_set_driver_override(hp.card, "se1-not-used");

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
	se1_attach(&spk);
	if (have_hp)
		se1_attach(&hp);
	return 0;
}
module_init(se1_sound_init);
/* no exit: it stays until the next restart */

MODULE_DESCRIPTION("iPhone SE speaker and headphone jack, all missing parts in one module");
MODULE_LICENSE("GPL");
