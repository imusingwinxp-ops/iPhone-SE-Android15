// SPDX-License-Identifier: GPL-2.0-only
/*
 * devm_snd_dmaengine_pcm_register() lives in the kernel, where it calls the
 * kernel's own PCM code, built without DMA. This one calls the module's.
 */
#include <linux/device.h>
#include <sound/dmaengine_pcm.h>

int se1_devm_pcm_register(struct device *dev,
			  const struct snd_dmaengine_pcm_config *config,
			  unsigned int flags);

static void se1_pcm_release(void *dev)
{
	snd_dmaengine_pcm_unregister(dev);
}

int se1_devm_pcm_register(struct device *dev,
			  const struct snd_dmaengine_pcm_config *config,
			  unsigned int flags)
{
	int ret = snd_dmaengine_pcm_register(dev, config, flags);

	return ret ?: devm_add_action_or_reset(dev, se1_pcm_release, dev);
}
