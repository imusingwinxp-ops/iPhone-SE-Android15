// SPDX-License-Identifier: GPL-2.0-only
/*
 * Connects Android's pretend vibrator to the iPhone SE's real motor.
 *
 * The emulator image has AOSP's example vibrator service, which answers every request and moves
 * nothing. This library is loaded into that service (LD_PRELOAD). It looks at each request before the
 * service does and plays it on the motor's force-feedback device (the se1-vib kernel module). The
 * service still sends Android all the answers and "finished" messages, so nothing else has to change.
 * It also tells Android what this motor can really do: on, off, strength and the ready-made effects.
 *
 * No Android headers are needed: the few functions of libbinder_ndk used here are public NDK ones.
 */
#include <linux/input.h>
#include <sys/ioctl.h>

typedef struct AIBinder AIBinder;
typedef struct AIBinder_Class AIBinder_Class;
typedef struct AParcel AParcel;
typedef struct AStatus AStatus;
typedef int (*transact_fn)(AIBinder *, unsigned, const AParcel *, AParcel *);
typedef AIBinder_Class *(*define_fn)(const char *, void *(*)(void *), void (*)(void *), transact_fn);

extern void *dlsym(void *, const char *);
#define RTLD_NEXT ((void *)-1L)
extern int open(const char *, int, ...);
extern int close(int);
extern int ioctl(int, unsigned long, ...);
extern long write(int, const void *, unsigned long);
extern int AParcel_getDataPosition(const AParcel *);
extern int AParcel_setDataPosition(const AParcel *, int);
extern int AParcel_readInt32(const AParcel *, int *);
extern int AParcel_readFloat(const AParcel *, float *);
extern int AParcel_writeInt32(AParcel *, int);
extern int AParcel_writeStatusHeader(AParcel *, const AStatus *);
extern AStatus *AStatus_newOk(void);
extern void AStatus_delete(AStatus *);

/* android.hardware.vibrator.IVibrator, version 2 */
enum { GET_CAPABILITIES = 1, OFF = 2, ON = 3, PERFORM = 4, SET_AMPLITUDE = 6, COMPOSE = 12 };
enum { CLICK, DOUBLE_CLICK, TICK, THUD, POP, HEAVY_CLICK, RINGTONE_1, TEXTURE_TICK = 21 };
#define CAPS (1 | 2 | 4)	/* "finished" messages for on() and perform(), and strength */

static transact_fn next_transact;
static int dev = -1, effect_id = -1, last_ms, last_level, logged;
static volatile int lock;

static void say(const char *what, int n)
{
	char b[96] = "<4>se1: vibration: ", d[12];
	int i = 19, k = 0, fd;

	if (logged >= 8 || (fd = open("/dev/kmsg", 1)) < 0)
		return;
	logged++;
	while (*what && i < 70)
		b[i++] = *what++;
	b[i++] = ' ';
	if (n < 0) {
		b[i++] = '-';
		n = -n;
	}
	do
		d[k++] = '0' + n % 10;
	while ((n /= 10) && k < 11);
	while (k)
		b[i++] = d[--k];
	b[i++] = '\n';
	write(fd, b, i);
	close(fd);
}

static int find_motor(void)
{
	static const char want[] = "iPhone SE vibration motor";
	char path[] = "/dev/input/event\0\0", name[64];
	int n, i, fd;

	for (n = 0; n < 32; n++) {
		path[16] = n < 10 ? '0' + n : '0' + n / 10;
		path[17] = n < 10 ? 0 : '0' + n % 10;
		fd = open(path, 2);
		if (fd < 0)
			continue;
		for (i = 0; i < 64; i++)
			name[i] = 0;
		if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) > 0) {
			for (i = 0; want[i] && name[i] == want[i]; i++)
				;
			if (!want[i]) {
				say("motor found, event", n);
				return fd;
			}
		}
		close(fd);
	}
	return -1;
}

/* times: how often; gap: ms between them. level: 0 stops. */
static void buzz(int ms, int level, int times, int gap)
{
	struct ff_effect e;
	struct input_event ev;
	unsigned i;

	while (__atomic_exchange_n(&lock, 1, __ATOMIC_ACQUIRE))
		;
	if (dev < 0)
		dev = find_motor();
	if (dev < 0)
		goto out;
	for (i = 0; i < sizeof(e); i++)
		((volatile char *)&e)[i] = 0;
	for (i = 0; i < sizeof(ev); i++)
		((volatile char *)&ev)[i] = 0;
	ev.type = EV_FF;
	if (level > 0 && ms > 0) {
		e.type = FF_RUMBLE;
		e.id = effect_id;
		e.replay.length = ms > 10000 ? 10000 : ms;
		e.replay.delay = times > 1 ? gap : 0;
		e.u.rumble.strong_magnitude = level > 0xffff ? 0xffff : level;
		if (ioctl(dev, EVIOCSFF, &e) < 0) {
			say("motor refused an effect", ms);
			close(dev);
			dev = effect_id = -1;
			goto out;
		}
		effect_id = e.id;
		ev.value = times;
	}
	if (effect_id >= 0) {
		ev.code = effect_id;
		write(dev, &ev, sizeof(ev));
	}
	last_ms = ms;
	last_level = level;
out:
	__atomic_store_n(&lock, 0, __ATOMIC_RELEASE);
}

static void perform(int effect, int strength)
{
	/* how long the motor runs for each effect: it needs about 35 ms to be felt at all */
	int ms = 40, times = 1;

	switch (effect) {
	case TICK:
	case TEXTURE_TICK:
		ms = 35;
		break;
	case DOUBLE_CLICK:
		times = 2;
		break;
	case THUD:
	case HEAVY_CLICK:
		ms = 65;
		break;
	default:
		if (effect >= RINGTONE_1)
			ms = 400;
	}
	buzz(ms, strength <= 0 ? 0x5555 : strength == 1 ? 0xaaaa : 0xffff, times, 90);
}

/* An array of CompositeEffect { int delayMs; int primitive; float scale; } becomes that many taps */
static void compose(const AParcel *in)
{
	int n = 0, i, here, there, size, delay = 0, prim = 0, taps = 0, gap = 0;
	float scale = 0, most = 0;

	if (AParcel_readInt32(in, &n) || n <= 0)
		return;
	for (i = 0; i < n && i < 16; i++) {
		if (AParcel_readInt32(in, &there) || !there)
			break;
		here = AParcel_getDataPosition(in);
		if (AParcel_readInt32(in, &size) || size < 16)
			break;
		if (AParcel_readInt32(in, &delay) || AParcel_readInt32(in, &prim) || AParcel_readFloat(in, &scale))
			break;
		if (prim > 0) {
			taps++;
			if (scale > most)
				most = scale;
			if (taps > 1 && delay > gap)
				gap = delay;
		}
		if (AParcel_setDataPosition(in, here + size))
			break;
	}
	if (taps)
		buzz(35, most < 0.3f ? 0x4ccc : (int)(most * 65535.0f), taps > 4 ? 4 : taps, gap < 70 ? 70 : gap > 400 ? 400 : gap);
}

static int transact(AIBinder *binder, unsigned code, const AParcel *in, AParcel *out)
{
	int at = AParcel_getDataPosition(in), a = 0, b = 0;
	AStatus *ok;
	float f = 0;

	switch (code) {
	case GET_CAPABILITIES:
		ok = AStatus_newOk();
		a = AParcel_writeStatusHeader(out, ok);
		AStatus_delete(ok);
		return a ? a : AParcel_writeInt32(out, CAPS);
	case OFF:
		buzz(0, 0, 0, 0);
		break;
	case ON:
		if (!AParcel_readInt32(in, &a)) {
			say("on, ms:", a);
			buzz(a, 0xffff, 1, 0);
		}
		break;
	case PERFORM:
		if (!AParcel_readInt32(in, &a) && !AParcel_readInt32(in, &b)) {
			say("effect", a);
			perform(a, b);
		}
		break;
	case SET_AMPLITUDE:
		if (!AParcel_readFloat(in, &f) && last_ms > 0 && f > 0) {
			a = (int)(f * 65535.0f);
			if (a != last_level)
				buzz(last_ms, a, 1, 0);
		}
		break;
	case COMPOSE:
		say("composed effect", 0);
		compose(in);
		break;
	}
	AParcel_setDataPosition(in, at);	/* the service reads it again from the start */
	return next_transact(binder, code, in, out);
}

/* Every kind of binder object is defined with this function: step in between for the vibrator's */
AIBinder_Class *AIBinder_Class_define(const char *name, void *(*create)(void *), void (*destroy)(void *),
				      transact_fn fn)
{
	static const char want[] = "android.hardware.vibrator.IVibrator";
	define_fn real = (define_fn)dlsym(RTLD_NEXT, "AIBinder_Class_define");
	int i;

	for (i = 0; want[i] && name[i] == want[i]; i++)
		;
	if (!want[i] && !name[i]) {
		next_transact = fn;
		fn = transact;
		say("connected to Android's vibrator service,", CAPS);
	}
	return real(name, create, destroy, fn);
}
