// SPDX-License-Identifier: GPL-2.0 OR MIT
/*
 * A steady battery percentage for the iPhone SE (2016).
 *
 * The gauge chip (TI bq27540) recalculates how much the battery can hold for
 * the load and temperature of the moment, so "full charge" and "remaining
 * charge" jump together, and its percentage with them: 67, 79, 68 within two
 * minutes. Their difference, the charge used since the battery was last full,
 * is counted and does not jump. This works the percentage out from that, over
 * a slowly averaged capacity, and lays it over the chip's own two files, which
 * Android's battery service reads. Nothing in the chip or charger is changed.
 *
 *   se1-battery           run
 *   se1-battery off       give Android the chip's own numbers back
 *   se1-battery sim       read "seconds left full percent uA uV full?" lines
 *                         and print the level, for tests
 */
#define PSY   "/sys/class/power_supply/battery/"
#define RUN   "/dev/se1-battery/"
#define STATE "/data/se1/power/"

typedef long long s64;

struct sample { s64 dt, left, full, pct, ua, uv, is_full; };

/* level and target in 1/1000 %, charge in uAh */
static s64 level = -1, avg_full, avg_time, avg_ua;
static s64 used3[3], pct6[6];
static int n_used, n_pct, n_low;
static s64 apart;

static s64 median(const s64 *v, int n)
{
	s64 t[12];
	int i, j;

	for (i = 0; i < n; i++) {
		for (j = i; j > 0 && t[j - 1] > v[i]; j--)
			t[j] = t[j - 1];
		t[j] = v[i];
	}
	return t[n / 2];
}

static s64 min_(s64 a, s64 b) { return a < b ? a : b; }
static s64 max_(s64 a, s64 b) { return a > b ? a : b; }

/* 1: counted, 0: the reading makes no sense */
static int step(const struct sample *s)
{
	s64 used, target, pct, gap, down = 50, tau;
	int charging, discharging, first = level < 0;

	if (s->left < 0 || s->full < 300000 || s->full > 2500000 ||
	    s->left > s->full || s->pct < 0 || s->pct > 100)
		return 0;

	used3[n_used++ % 3] = s->full - s->left;
	used = median(used3, n_used < 3 ? n_used : 3);
	pct6[n_pct++ % 6] = s->pct;
	pct = median(pct6, n_pct < 6 ? n_pct : 6);

	/* A plain average at first, then over about two hours */
	if (!avg_full)
		avg_full = s->full;
	if (avg_time < 300)
		avg_time = 300;
	avg_time = min_(avg_time + s->dt, 7200);
	tau = avg_time;
	avg_full += (s->full - avg_full) * min_(s->dt, tau) / tau;

	/* Current over about a minute, to know which way the level may go */
	avg_ua = n_pct == 1 ? s->ua :
		 avg_ua + (s->ua - avg_ua) * min_(s->dt, 60) / 60;
	charging = avg_ua > 30000;
	discharging = avg_ua < -30000;

	target = min_(max_((avg_full - used) * 100000 / avg_full, 0), 100000);
	/* Near empty the chip knows best when the phone will stop: follow it */
	if (pct < 15) {
		target = (pct * target + (15 - pct) * pct * 1000) / 15;
		down = 150;
	}
	if (s->is_full)
		target = 100000;

	n_low = (s->uv > 0 && s->uv < 3350000) ? n_low + 1 : 0;
	if (n_low >= 3 || pct <= 1) {
		target = min_(target, pct * 1000);
		down = 500;
	}

	if (first) {
		level = target;
		return 1;
	}
	gap = target - level;
	apart = (gap > 5000 || gap < -5000) ? apart + s->dt : 0;
	if (gap < 0) {
		if (!charging)
			level -= min_(-gap, down * s->dt);
		else if (apart > 300)
			level -= min_(-gap, 17 * s->dt);
	} else if (gap > 0) {
		if (charging || s->is_full)
			level += min_(gap, 50 * s->dt);
		else if (!discharging || apart > 300)
			level += min_(gap, 17 * s->dt);
	}
	return 1;
}

static int shown(void)
{
	static int v = -1;

	/* Hovering between two numbers is not a change: wait for 3/4 of one */
	if (v < 0 || level - v * 1000 >= 750 || v * 1000 - level >= 750)
		v = (level + 500) / 1000;

	/* 0 makes Android switch off: only when the chip says so too */
	return v == 0 && median(pct6, n_pct < 6 ? n_pct : 6) > 0 ? 1 : v;
}

static s64 number(const char *p, const char **end)
{
	s64 v = 0;
	int neg;

	while (*p == ' ' || *p == '\n')
		p++;
	neg = *p == '-';
	p += neg;
	while (*p >= '0' && *p <= '9')
		v = v * 10 + *p++ - '0';
	if (end)
		*end = p;
	return neg ? -v : v;
}

/* From here on: files. An error is -1000000000 */
#define BAD (-1000000000LL)

static s64 get(int fd)
{
	char b[32];
	int n;

	if (fd < 0 || lseek(fd, 0, SEEK_SET) < 0)
		return BAD;
	n = read(fd, b, sizeof(b) - 1);
	if (n <= 0 || !(b[0] == '-' || (b[0] >= '0' && b[0] <= '9')))
		return BAD;
	b[n] = 0;
	return number(b, 0);
}

/* Always the same length, in one write: a reader never sees half a number */
static void put(int fd, s64 v)
{
	char b[13], t[13];
	int i = 0, n = 0;

	do t[n++] = '0' + v % 10; while ((v /= 10) && n < 12);
	while (n)
		b[i++] = t[--n];
	while (i < 12)
		b[i++] = '\n';
	lseek(fd, 0, SEEK_SET);
	write(fd, b, 12);
}

static void save(void)
{
	char b[96];
	int fd, n = snprintf(b, sizeof(b), "%lld %lld %lld\n", level, avg_full, avg_time);

	fd = open(STATE "state.new", O_WRONLY | O_CREAT | O_TRUNC, 0644);
	if (fd < 0)
		return;
	n = write(fd, b, n) == n;
	close(fd);
	if (n)
		__nolibc_syscall5(__NR_renameat2, AT_FDCWD, STATE "state.new", AT_FDCWD, STATE "state", 0);
}

static s64 restore(void)
{
	char b[96];
	const char *p = b;
	s64 l = -1, f, t;
	int fd = open(STATE "state", O_RDONLY), n;

	if (fd < 0)
		return -1;
	n = read(fd, b, sizeof(b) - 1);
	close(fd);
	if (n <= 0)
		return -1;
	b[n] = 0;
	l = number(p, &p); f = number(p, &p); t = number(p, &p);
	if (l < 0 || l > 100000 || f < 300000 || f > 2500000 || t < 0 || t > 7200)
		return -1;
	avg_full = f;
	avg_time = t;
	return l;
}

static s64 now(void)
{
	struct timespec t;

	clock_gettime(CLOCK_BOOTTIME, &t);
	return t.tv_sec;
}

static void uncover(void)
{
	int i;

	for (i = 0; i < 8 && !umount2(PSY "capacity", 2); i++)
		;
	for (i = 0; i < 8 && !umount2(PSY "charge_full", 2); i++)
		;
}

static int sim(void)
{
	static char b[1 << 20];
	const char *p = b;
	int n = 0, r;

	while (n < (int)sizeof(b) - 1 && (r = read(0, b + n, sizeof(b) - 1 - n)) > 0)
		n += r;
	b[n] = 0;
	while (*p) {
		struct sample s;

		s.dt = number(p, &p); s.left = number(p, &p); s.full = number(p, &p);
		s.pct = number(p, &p); s.ua = number(p, &p); s.uv = number(p, &p);
		s.is_full = number(p, &p);
		while (*p == '\n' || *p == ' ')
			p++;
		r = step(&s);
		printf("%d %lld %lld %d\n", level < 0 ? -1 : shown(), level, avg_full, r);
	}
	return 0;
}

int main(int argc, char **argv)
{
	int left, full, pct, ua, uv, st, out, out_full, ev, log, last = -1, bad = 0;
	s64 old, t, prev;

	if (argc > 1 && argv[1][0] == 's')
		return sim();

	uncover();
	if (argc > 1)
		return 0;
	left = open(PSY "charge_now", O_RDONLY);
	full = open(PSY "charge_full", O_RDONLY);
	pct = open(PSY "capacity", O_RDONLY);
	ua = open(PSY "current_now", O_RDONLY);
	uv = open(PSY "voltage_now", O_RDONLY);
	st = open(PSY "status", O_RDONLY);
	ev = open(PSY "uevent", O_WRONLY);
	/* init starts services so that others cannot read their files: Android's must */
	umask(022);
	mkdir("/dev/se1-battery", 0755);
	chmod("/dev/se1-battery", 0755);
	out = open(RUN "capacity", O_RDWR | O_CREAT | O_TRUNC, 0644);
	out_full = open(RUN "charge_full", O_RDWR | O_CREAT | O_TRUNC, 0644);
	chmod(RUN "capacity", 0644);
	chmod(RUN "charge_full", 0644);
	log = open(STATE "log", O_WRONLY | O_CREAT | O_APPEND, 0644);
	if (log >= 0 && lseek(log, 0, SEEK_END) > 300000)
		ftruncate(log, 0);
	if (left < 0 || full < 0 || pct < 0 || out < 0 || out_full < 0)
		return 1;
	old = restore();
	prev = now();
	for (;;) {
		struct sample s;
		char b[160];
		s64 again;
		int n;

		/* Both numbers must come from the same calculation */
		s.full = get(full);
		s.left = get(left);
		again = get(full);
		s.pct = get(pct);
		s.ua = get(ua);
		s.uv = get(uv);
		n = lseek(st, 0, SEEK_SET) < 0 ? 0 : read(st, b, 4);
		s.is_full = n == 4 && b[0] == 'F' && b[1] == 'u';
		t = now();
		s.dt = min_(max_(t - prev, 0), 600);

		if (again != s.full || s.ua == BAD || !step(&s)) {
			/* A minute without an answer: give Android the chip's files back */
			if (++bad >= 12) {
				uncover();
				return 1;
			}
			sleep(again != s.full ? 1 : 5);
			continue;
		}
		bad = 0;
		prev = t;
		if (old >= 0) {
			/* Same charge as before the restart: carry on from there */
			if (level - old < 5000 && old - level < 5000)
				level = old;
			old = -1;
		}
		put(out_full, avg_full);
		if (shown() != last) {
			int start = last < 0;

			last = shown();
			put(out, last);
			if (start && (mount(RUN "capacity", PSY "capacity", "none", 4096, 0) ||
				      mount(RUN "charge_full", PSY "charge_full", "none", 4096, 0))) {
				uncover();
				return 1;
			}
			if (ev >= 0)
				write(ev, "change", 6);
			save();
			n = snprintf(b, sizeof(b), "%lld shown=%d chip=%d left=%lld full=%lld avg=%lld uA=%lld uV=%lld\n",
				     t, last, (int)s.pct, s.left / 1000, s.full / 1000, avg_full / 1000, s.ua, s.uv);
			if (log >= 0)
				write(log, b, n);
		}
		sleep(5);
	}
}
