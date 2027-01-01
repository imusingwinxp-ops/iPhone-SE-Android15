#!/usr/bin/env python3
"""Changes to copies of two kernel sources, run by scripts/75-sound.sh in its build folder.

They get their own driver names, so they don't clash with the kernel's. The speaker port takes stereo,
because Android can't mix into a mono output, and blends left and right for the one speaker.
"""
import re
def sub(s,a,b):
    assert s.count(a)==1,(s.count(a),a); return s.replace(a,b)
s=open('s8000-mca.c').read()
s,n=re.subn(r'(static struct platform_driver s8000_mca_driver = \{\s*\.driver = \{\s*\.name = )"s8000-mca"',r'\1"se1-s8000-mca"',s); assert n==1
# Android only mixes into stereo: take stereo, send both channels, and blend them for the one speaker in slot 0
i=s.index('static const struct s8000_mca_hw s8000_tdm_mca_hw = {'); j=s.index('\n};',i); h=s[i:j]
h=sub(h,'\t.channels = 1,\n','\t.channels = 2,\n'); h=sub(h,'\t.haptic_layout = true,\n',''); h=sub(h,'\t.tx_slots = 0x2,\n','\t.tx_slots = 0x3,\n'); s=s[:i]+h+s[j:]
s=sub(s,'tx_slots = mca->tdm_tx_mask ?: mca->hw->tx_slots;','tx_slots = mca->hw->tx_slots;')
s=sub(s,'''		for (i = 0; i < n; i++)
			sample[i] /= div;
		return 0;
''','''		for (i = 0; i + 1 < n; i += 2)
			sample[i] = sample[i + 1] = (sample[i] + sample[i + 1]) / (2 * div);
		return 0;
''')
open('s8000-mca.c','w').write(s)
s=open('simple-card.c').read(); open('simple-card.c','w').write(sub(s,'.name = "asoc-simple-card"','.name = "se1-simple-card"'))
