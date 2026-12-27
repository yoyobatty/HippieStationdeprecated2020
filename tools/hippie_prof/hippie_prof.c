/*
 * hippie_prof.dll: a sampling profiler for BYOND, cheap enough to leave on all round.
 *
 * BYOND's own profiler (world.Profile) times every proc call and adds ~255 ns to each. This one does two things instead:
 *  - the game's thread: a hook on byondcore's exec_proc (every proc run, and every resume after a sleep) pushes the proc's
 *    id onto a shadow stack and pops it afterwards. Nothing else: no clock, no queue, no allocation.
 *  - a thread of its own: reads that stack about every millisecond and adds the time since its last look to the proc on
 *    top (self) and to every proc on the stack once (total). When no proc is running it's put down to BYOND itself: the
 *    server tick, sending the map, or waiting. The last ~65 s of samples are kept, so after a freeze the procs that held
 *    the server can be named: the sampler kept counting while the game stood still.
 * The stack is read without stopping the game's thread, so a sample can catch it mid-push: a proc id one call stale, never a
 * bad one (ids are checked against the proc table). A runtime error that unwinds past the hook leaves the depth high until
 * the next hooked frame below it returns, which puts it back, or the next server tick, which starts it from 0.
 *
 * Where exec_proc, server_tick, send_maps and the string, misc and proc tables are in byondcore.dll comes from byond-tracy
 * (BSD, (c) 2022 anon; ParadiseSS13 fork's offsets/windows.h) for 516.1666; for 516.1688, 516.1689 and 516.1694 they were found
 * by matching code with a known build's (tools/hippie_prof/find_offsets.py). An unknown build is refused, not guessed at.
 *
 * The last ~16 s of whole stacks are kept as well (the 32 frames nearest the top of each), so a spike can be put down to
 * what called what, not just the proc it ended in: stacks <ms> [count].
 *
 * Exports (call_ext string procs): start, stop, dump [clear], recent <ms>, stacks <ms> [count], status, blackbox [dir] (the crash
 * black box), census [top] and refs <ref> [max] (BYOND's own object tables, 516.1689 and 516.1694), each in its section. Results are JSON.
 * Build: tools/hippie_prof/build.bat (32-bit, like BYOND).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dbghelp.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define EXPORT __declspec(dllexport)

/* byond types (from byond-tracy) */
struct object {
	union { unsigned padding; unsigned char type; };
	union { unsigned i; float f; };
};
struct string {
	char *data;
	unsigned id;
	struct string *left;
	struct string *right;
	unsigned refcount;
	unsigned unk0;
	unsigned len;
};
struct proc {
	unsigned procdef;
	/* more we don't use */
};

typedef struct object (__cdecl *exec_proc_fn)(struct proc *);
typedef int (__stdcall *server_tick_fn)(void);
typedef void (__cdecl *send_maps_fn)(void);
typedef int (*get_build_fn)(void);

struct build_offsets {
	int build;
	unsigned strings, strings_len, miscs, miscs_len, procdefs, procdefs_len, procdef_desc, exec_proc, server_tick, send_maps, prologues;
};
static const struct build_offsets known_builds[] = {
	{1666, 0x0042CA18, 0x0042CA1C, 0x0042CA2C, 0x0042CA30, 0x0042CA3C, 0x0042CA40, 0x001C002C, 0x0013D6D0, 0x002287E0, 0x001DA860, 0x00050606},
	{1688, 0x00430BF0, 0x00430BF4, 0x00430C00, 0x00430C04, 0x00430C10, 0x00430C14, 0x001C002C, 0x0013E750, 0x00229950, 0x001DB7B0, 0x00050606},
	{1689, 0x00431BF0, 0x00431BF4, 0x00431C00, 0x00431C04, 0x00431C10, 0x00431C14, 0x001C002C, 0x0013E9F0, 0x00229CA0, 0x001DBA90, 0x00050606},
	{1694, 0x00431C30, 0x00431C34, 0x00431C40, 0x00431C44, 0x00431C50, 0x00431C54, 0x001C002C, 0x0013F060, 0x0022A2D0, 0x001DC160, 0x00050606},
};

/* what BYOND has, once found */
static struct string ***byond_strings;
static unsigned *byond_strings_len;
static char **byond_procdefs;
static unsigned *byond_procdefs_len;
static unsigned procdef_size, procdef_path;
static exec_proc_fn orig_exec_proc;
static server_tick_fn orig_server_tick;
static send_maps_fn orig_send_maps;
static int hooked;
static int hooks_attempted;
static int byond_build;

/* the shadow stack: written by the game's thread only */
#define STACK_MAX 1024
static volatile unsigned shadow[STACK_MAX];
static volatile int depth;
/* what BYOND is doing when no proc is: 0 waiting, 1 server tick, 2 sending the map */
static volatile int phase;
enum { PHASE_IDLE, PHASE_TICK, PHASE_MAPS, PHASES };
static const char *const phase_names[PHASES] = {"(idle: between ticks)", "(BYOND: server tick, outside procs)", "(BYOND: sending the map)"};

/* the sampler's figures: microseconds */
static unsigned proc_count;
/* What self_us, total_us and seen_stamp have room for: a later world's .dmb can have fewer procs than the one they were made for */
static unsigned proc_capacity;
static unsigned long long *self_us, *total_us;
static unsigned *seen_stamp, stamp;
static unsigned long long phase_us[PHASES];
static unsigned long long samples, sampled_us;
static volatile int sampling;
static HANDLE sampler_thread;
static LARGE_INTEGER qpf;
static CRITICAL_SECTION figures_lock;

/* the last ~65 s of samples, for freezes */
#define RING 65536
struct sample { long long at_us; unsigned top; unsigned dt_us; };
static struct sample ring[RING];
static volatile unsigned ring_pos;

/* the last ~16 s of stacks: the top STACK_KEEP frames of each sample, bottom first */
#define STACK_RING 16384
#define STACK_KEEP 32
struct stack_sample { long long at_us; unsigned dt_us; unsigned short kept; unsigned short depth; unsigned ids[STACK_KEEP]; };
static struct stack_sample *stack_ring;
static volatile unsigned stack_pos;

static char *result;

/* ---- hooks: the game's thread ---- */

#ifdef BLACKBOX_TEST
/* Test builds only (cl /DBLACKBOX_TEST): crash_test N makes the proc started N calls later write through null inside this hook, on
   the game's thread, where BYOND catches it and stops the world; tools/hippie_prof/blackbox_check runs it. */
static volatile int crash_countdown;
EXPORT const char *crash_test(int n, char **v) {
	crash_countdown = (n >= 1 && v && v[0]) ? atoi(v[0]) : 3;
	return "armed";
}
#endif

static struct object __cdecl hook_exec_proc(struct proc *p) {
#ifdef BLACKBOX_TEST
	if(crash_countdown > 0 && --crash_countdown == 0)
		*(volatile int *)0 = 1;
#endif
	int d = depth;
	if(d < STACK_MAX)
		shadow[d] = p->procdef;
	depth = d + 1;
	struct object r = orig_exec_proc(p);
	depth = d;
	return r;
}

static int __stdcall hook_server_tick(void) {
	/* No proc frame is on the game thread's native stack here (a sleeping proc returns out of exec_proc; it doesn't hold the
	   stack), so the depth is 0 by rights. A runtime error that unwound past a hooked frame with nothing hooked below it to
	   put the depth back left it high; it's put right here, once a tick. */
	depth = 0;
	phase = PHASE_TICK;
	int r = orig_server_tick();
	phase = PHASE_IDLE;
	return r;
}

static void __cdecl hook_send_maps(void) {
	int before = phase;
	phase = PHASE_MAPS;
	orig_send_maps();
	phase = before;
}

/* ---- the sampler: its own thread ---- */

static long long now_us(void) {
	LARGE_INTEGER t;
	QueryPerformanceCounter(&t);
	return (long long)(t.QuadPart * 1000000 / qpf.QuadPart);
}

static DWORD WINAPI sampler(LPVOID unused) {
	(void)unused;
	SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
	HANDLE timer = CreateWaitableTimerExW(NULL, NULL, 0x00000002 /* CREATE_WAITABLE_TIMER_HIGH_RESOLUTION */, TIMER_ALL_ACCESS);
	long long last = now_us();
	while(sampling) {
		if(timer) {
			LARGE_INTEGER due;
			due.QuadPart = -10000; /* 1 ms */
			SetWaitableTimer(timer, &due, 0, NULL, NULL, FALSE);
			WaitForSingleObject(timer, 5);
		} else {
			Sleep(1);
		}
		long long t = now_us();
		unsigned dt = (unsigned)(t - last);
		last = t;
		if(dt > 1000000)
			dt = 1000000; /* the machine slept */
		int d = depth;
		if(d > STACK_MAX)
			d = STACK_MAX;
		unsigned top = 0xFFFFFFFFu;
		EnterCriticalSection(&figures_lock);
		if(d <= 0) {
			int ph = phase;
			phase_us[ph >= 0 && ph < PHASES ? ph : 0] += dt;
		} else {
			top = shadow[d - 1];
			if(top < proc_count)
				self_us[top] += dt;
			stamp++;
			for(int i = 0; i < d; i++) {
				unsigned id = shadow[i];
				if(id < proc_count && seen_stamp[id] != stamp) {
					seen_stamp[id] = stamp;
					total_us[id] += dt;
				}
			}
		}
		samples++;
		sampled_us += dt;
		LeaveCriticalSection(&figures_lock);
		unsigned pos = ring_pos;
		ring[pos % RING].at_us = t;
		ring[pos % RING].top = top;
		ring[pos % RING].dt_us = dt;
		ring_pos = pos + 1;
		if(stack_ring) {
			struct stack_sample *ss = &stack_ring[stack_pos % STACK_RING];
			int from = d > STACK_KEEP ? d - STACK_KEEP : 0;
			int kept = d > 0 ? d - from : 0;
			for(int i = 0; i < kept; i++)
				ss->ids[i] = shadow[from + i];
			ss->kept = (unsigned short)kept;
			ss->depth = (unsigned short)(d > 65535 ? 65535 : (d < 0 ? 0 : d));
			ss->at_us = t;
			ss->dt_us = dt;
			stack_pos = stack_pos + 1;
		}
	}
	if(timer)
		CloseHandle(timer);
	return 0;
}

/* ---- finding BYOND ---- */

static void *trampolines;

/* Overwrite the first `size` bytes of `target` (whole instructions) with a jump to `detour`; returns the original's start */
static void *install_hook(void *target, void *detour, unsigned size, unsigned char *tramp) {
	memcpy(tramp, target, size);
	tramp[size] = 0xE9;
	*(int *)(tramp + size + 1) = (int)((char *)target + size - (char *)(tramp + size + 5));
	DWORD old;
	if(!VirtualProtect(target, size, PAGE_EXECUTE_READWRITE, &old))
		return NULL;
	unsigned char *t = (unsigned char *)target;
	t[0] = 0xE9;
	*(int *)(t + 1) = (int)((char *)detour - (char *)(t + 5));
	for(unsigned i = 5; i < size; i++)
		t[i] = 0x90;
	VirtualProtect(target, size, old, &old);
	FlushInstructionCache(GetCurrentProcess(), target, size);
	return tramp;
}

static const char *find_byond(void) {
	HMODULE core = GetModuleHandleA("byondcore.dll");
	if(!core)
		return "byondcore.dll not loaded";
	get_build_fn get_build = (get_build_fn)GetProcAddress(core, "?GetByondBuild@ByondLib@@QAEJXZ");
	if(!get_build)
		return "GetByondBuild not found";
	byond_build = get_build();
	const struct build_offsets *o = NULL;
	for(unsigned i = 0; i < sizeof(known_builds) / sizeof(known_builds[0]); i++)
		if(known_builds[i].build == byond_build)
			o = &known_builds[i];
	if(!o)
		return "unsupported BYOND build";
	char *base = (char *)core;
	byond_strings = (struct string ***)(base + o->strings);
	byond_strings_len = (unsigned *)(base + o->strings_len);
	byond_procdefs = (char **)(base + o->procdefs);
	byond_procdefs_len = (unsigned *)(base + o->procdefs_len);
	procdef_size = o->procdef_desc & 0xFF;
	procdef_path = (o->procdef_desc >> 8) & 0xFF;
	/* sanity before touching any code: the tables must look like tables */
	if(*byond_procdefs_len == 0 || *byond_procdefs_len > 2000000 || *byond_strings_len == 0 || *byond_strings_len > 50000000 || !*byond_procdefs || !*byond_strings)
		return "BYOND's tables don't look right for this build: not hooking";
	trampolines = VirtualAlloc(NULL, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
	if(!trampolines)
		return "no memory for trampolines";
	/* Hooking is tried once only: a hook that went in stays in even if a later one fails, so a second try would hook the
	   hook (exec_proc's trampoline would jump back into hook_exec_proc) */
	if(hooks_attempted)
		return "hooking failed before: not trying again in this process";
	hooks_attempted = 1;
	/* byondcore jumps into this DLL as soon as the first hook is in: it must never be unloaded from then on, even if a later
	   hook fails (BYOND unloads call_ext DLLs at world close) */
	HMODULE self;
	GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN, (LPCSTR)hook_exec_proc, &self);
	unsigned char *tr = (unsigned char *)trampolines;
	orig_exec_proc = (exec_proc_fn)install_hook(base + o->exec_proc, (void *)hook_exec_proc, (o->prologues >> 0) & 0xFF, tr);
	orig_server_tick = (server_tick_fn)install_hook(base + o->server_tick, (void *)hook_server_tick, (o->prologues >> 8) & 0xFF, tr + 64);
	orig_send_maps = (send_maps_fn)install_hook(base + o->send_maps, (void *)hook_send_maps, (o->prologues >> 16) & 0xFF, tr + 128);
	if(!orig_exec_proc || !orig_server_tick || !orig_send_maps)
		return "couldn't hook";
	hooked = 1;
	return NULL;
}

static const char *proc_name(unsigned id) {
	if(id >= *byond_procdefs_len)
		return "?";
	char *pd = *byond_procdefs + id * procdef_size;
	unsigned sid = *(unsigned *)(pd + procdef_path);
	if(sid >= *byond_strings_len)
		return "?";
	struct string *s = (*byond_strings)[sid];
	return s && s->data ? s->data : "?";
}

/* ---- output ---- */

struct buf { char *p; size_t len, cap; };
static void put(struct buf *b, const char *s) {
	size_t n = strlen(s);
	if(b->len + n + 1 > b->cap) {
		b->cap = (b->len + n + 1) * 2 + 4096;
		b->p = (char *)realloc(b->p, b->cap);
	}
	memcpy(b->p + b->len, s, n + 1);
	b->len += n;
}
static void put_name(struct buf *b, const char *s) {
	char tmp[8];
	put(b, "\"");
	for(; *s; s++) {
		if(*s == '"' || *s == '\\') {
			tmp[0] = '\\'; tmp[1] = *s; tmp[2] = 0;
			put(b, tmp);
		} else if((unsigned char)*s < 0x20) {
			put(b, " ");
		} else {
			tmp[0] = *s; tmp[1] = 0;
			put(b, tmp);
		}
	}
	put(b, "\"");
}
static const char *finish(struct buf *b) {
	free(result);
	result = b->p;
	return result ? result : "";
}

static void reset_figures(void) {
	memset(self_us, 0, sizeof(*self_us) * proc_count);
	memset(total_us, 0, sizeof(*total_us) * proc_count);
	memset(phase_us, 0, sizeof(phase_us));
	samples = 0;
	sampled_us = 0;
}

/* Once per process: the clock and the lock the sampler and the readers share */
static void init_once(void) {
	static int done;
	if(done)
		return;
	done = 1;
	QueryPerformanceFrequency(&qpf);
	InitializeCriticalSection(&figures_lock);
}

/* The hooks, once per process (blackbox() puts them in too, for its DM stacks); NULL or why not */
static const char *ensure_hooked(void) {
	init_once();
	return hooked ? NULL : find_byond();
}

/* start: hooks BYOND (once) and starts the sampler. Returns "ok <build> <procs>" or why not */
EXPORT const char *start(int n, char **v) {
	(void)n; (void)v;
	static char msg[256];
	const char *err = ensure_hooked();
	if(err) {
		snprintf(msg, sizeof msg, "error: %s (BYOND build %d)", err, byond_build);
		return msg;
	}
	if(!self_us) {
		/* the first start in this process (blackbox() may have hooked BYOND before it, without the figures) */
		proc_count = proc_capacity = *byond_procdefs_len;
		self_us = (unsigned long long *)calloc(proc_count, sizeof(*self_us));
		total_us = (unsigned long long *)calloc(proc_count, sizeof(*total_us));
		seen_stamp = (unsigned *)calloc(proc_count, sizeof(*seen_stamp));
		stack_ring = (struct stack_sample *)calloc(STACK_RING, sizeof(*stack_ring));
	} else {
		/* Started before: a new world in the same dd.exe (a reboot, or Stop and Start in Dream Daemon). The pinned DLL outlives the
		   world, and BYOND has read the .dmb again, which may have been rebuilt in between: its procs are counted afresh and the figures
		   start from nothing. Before, a round's profiler.json held every world since the process started, filed under the first .dmb's
		   proc numbers, so a rebuild put time under the wrong names (round-20.48.49: "/turf/open/openspace/rcd_act" 1.19 s), and procs
		   numbered past the first .dmb's count weren't counted at all. */
		EnterCriticalSection(&figures_lock);
		unsigned now = *byond_procdefs_len;
		if(now > proc_capacity) {
			unsigned long long *s = (unsigned long long *)calloc(now, sizeof(*s));
			unsigned long long *t = (unsigned long long *)calloc(now, sizeof(*t));
			unsigned *seen = (unsigned *)calloc(now, sizeof(*seen));
			if(s && t && seen) {
				free(self_us);
				free(total_us);
				free(seen_stamp);
				self_us = s;
				total_us = t;
				seen_stamp = seen;
				proc_capacity = now;
			} else {
				free(s);
				free(t);
				free(seen);
				now = proc_capacity;
			}
		}
		proc_count = now;
		reset_figures();
		memset(seen_stamp, 0, sizeof(*seen_stamp) * proc_capacity);
		ring_pos = 0; /* the last world's samples, under its numbers: not for recent or stacks */
		stack_pos = 0;
		LeaveCriticalSection(&figures_lock);
	}
	if(!sampling) {
		sampling = 1;
		sampler_thread = CreateThread(NULL, 0, sampler, NULL, 0, NULL);
	}
	snprintf(msg, sizeof msg, "ok %d %u", byond_build, proc_count);
	return msg;
}

/* stop: stops the sampler; the hooks stay (they cost a push and a pop) */
EXPORT const char *stop(int n, char **v) {
	(void)n; (void)v;
	if(sampling) {
		sampling = 0;
		WaitForSingleObject(sampler_thread, 1000);
		CloseHandle(sampler_thread);
	}
	return "ok";
}

static int cmp_self(const void *a, const void *b) {
	unsigned x = *(const unsigned *)a, y = *(const unsigned *)b;
	return self_us[y] > self_us[x] ? 1 : (self_us[y] < self_us[x] ? -1 : 0);
}

/* dump [clear]: every proc with time, like world.Profile(json) - name, self, total (seconds), samples - plus BYOND's own parts
   under names in brackets. "clear" starts the figures afresh. */
EXPORT const char *dump(int n, char **v) {
	struct buf b = {0};
	if(!hooked)
		return "[]";
	EnterCriticalSection(&figures_lock);
	unsigned *ids = (unsigned *)malloc(sizeof(unsigned) * proc_count);
	unsigned count = 0;
	for(unsigned i = 0; i < proc_count; i++)
		if(total_us[i])
			ids[count++] = i;
	qsort(ids, count, sizeof(unsigned), cmp_self);
	char num[160];
	put(&b, "[");
	for(int ph = 0; ph < PHASES; ph++) {
		put(&b, ph ? "," : "");
		put(&b, "{\"name\":");
		put_name(&b, phase_names[ph]);
		snprintf(num, sizeof num, ",\"self\":%.6f,\"total\":%.6f}", phase_us[ph] / 1e6, phase_us[ph] / 1e6);
		put(&b, num);
	}
	for(unsigned k = 0; k < count; k++) {
		unsigned i = ids[k];
		put(&b, ",{\"name\":");
		put_name(&b, proc_name(i));
		snprintf(num, sizeof num, ",\"self\":%.6f,\"total\":%.6f}", self_us[i] / 1e6, total_us[i] / 1e6);
		put(&b, num);
	}
	put(&b, "]");
	free(ids);
	if(n >= 1 && v && v[0] && !strcmp(v[0], "clear"))
		reset_figures();
	LeaveCriticalSection(&figures_lock);
	return finish(&b);
}

/* recent <ms>: the procs on top of the stack in the last <ms> of real time, most first, from the ring: what held the server
   in a freeze that's just ended */
EXPORT const char *recent(int n, char **v) {
	struct buf b = {0};
	if(!hooked)
		return "[]";
	long long window = (n >= 1 && v && v[0]) ? atoll(v[0]) * 1000 : 30000000;
	long long since = now_us() - window;
	unsigned long long *us = (unsigned long long *)calloc(proc_count + PHASES, sizeof(*us));
	unsigned end = ring_pos;
	unsigned first = end > RING ? end - RING : 0;
	for(unsigned p = end; p > first; p--) {
		struct sample *s = &ring[(p - 1) % RING];
		if(s->at_us < since)
			break;
		us[s->top < proc_count ? s->top : proc_count] += s->dt_us;
	}
	char num[96];
	put(&b, "[");
	int first_out = 1;
	for(int k = 0; k < 10; k++) {
		unsigned best = 0xFFFFFFFFu;
		unsigned long long best_us = 0;
		for(unsigned i = 0; i <= proc_count; i++)
			if(us[i] > best_us) {
				best_us = us[i];
				best = i;
			}
		if(best == 0xFFFFFFFFu)
			break;
		put(&b, first_out ? "{\"name\":" : ",{\"name\":");
		first_out = 0;
		put_name(&b, best < proc_count ? proc_name(best) : "(BYOND, outside procs)");
		snprintf(num, sizeof num, ",\"self\":%.6f}", best_us / 1e6);
		put(&b, num);
		us[best] = 0;
	}
	put(&b, "]");
	free(us);
	return finish(&b);
}

/* stacks <ms> [count]: the stacks the game's thread was in over the last <ms> of real time, the same ones together, the
   heaviest first (count of them, 5 by default): [{"ms":12.3,"depth":40,"stack":["bottom", ..., "top"]}, ...]. "depth" is how deep
   it really was; "stack" is its top 32 frames. Time with no proc running isn't in it. */
static unsigned stack_hash(const struct stack_sample *ss) {
	unsigned h = 2166136261u ^ ss->kept;
	for(int i = 0; i < ss->kept; i++)
		h = (h ^ ss->ids[i]) * 16777619u;
	return h;
}

static int same_stack(const struct stack_sample *a, const struct stack_sample *b) {
	if(a->kept != b->kept)
		return 0;
	for(int i = 0; i < a->kept; i++)
		if(a->ids[i] != b->ids[i])
			return 0;
	return 1;
}

EXPORT const char *stacks(int n, char **v) {
	struct buf b = {0};
	if(!hooked || !stack_ring)
		return "[]";
	long long window = (n >= 1 && v && v[0]) ? atoll(v[0]) * 1000 : 1000000;
	int count = (n >= 2 && v && v[1]) ? atoi(v[1]) : 5;
	if(count < 1)
		count = 1;
	if(count > 50)
		count = 50;
	long long since = now_us() - window;
	unsigned end = stack_pos;
	unsigned first = end > STACK_RING ? end - STACK_RING : 0;
	/* the window's samples, newest first, grouped by stack in an open-addressed table */
	unsigned slots = 1;
	while(slots < 2 * (end - first) + 2)
		slots <<= 1;
	unsigned *group = (unsigned *)malloc(slots * sizeof(unsigned)); /* table: sample index + 1 of a group's first, 0 empty */
	unsigned long long *group_us = (unsigned long long *)calloc(slots, sizeof(unsigned long long));
	memset(group, 0, slots * sizeof(unsigned));
	for(unsigned p = end; p > first; p--) {
		unsigned idx = (p - 1) % STACK_RING;
		struct stack_sample *ss = &stack_ring[idx];
		if(ss->at_us < since)
			break;
		if(!ss->kept)
			continue;
		unsigned h = stack_hash(ss) & (slots - 1);
		while(group[h] && !same_stack(&stack_ring[group[h] - 1], ss))
			h = (h + 1) & (slots - 1);
		if(!group[h])
			group[h] = idx + 1;
		group_us[h] += ss->dt_us;
	}
	char num[96];
	put(&b, "[");
	for(int k = 0; k < count; k++) {
		unsigned best = 0xFFFFFFFFu;
		unsigned long long best_us = 0;
		for(unsigned h = 0; h < slots; h++)
			if(group[h] && group_us[h] > best_us) {
				best_us = group_us[h];
				best = h;
			}
		if(best == 0xFFFFFFFFu)
			break;
		struct stack_sample *ss = &stack_ring[group[best] - 1];
		snprintf(num, sizeof num, "%s{\"ms\":%.1f,\"depth\":%d,\"stack\":[", k ? "," : "", best_us / 1000.0, (int)ss->depth);
		put(&b, num);
		for(int i = 0; i < ss->kept; i++) {
			if(i)
				put(&b, ",");
			put_name(&b, ss->ids[i] < proc_count ? proc_name(ss->ids[i]) : "?");
		}
		put(&b, "]}");
		group_us[best] = 0;
	}
	put(&b, "]");
	free(group);
	free(group_us);
	return finish(&b);
}

/* ---- the black box: what a crash leaves behind ----
   When dd.exe crashed, Windows kept only native offsets, and a crash inside a DLL BYOND had already unloaded (rust_g 2026-11-10..14,
   the dashboard 2026-12-02) didn't even name the DLL. blackbox <dir> sets an unhandled-exception filter for the whole process. On a
   crash it writes <dir>/<date>_<time>_<pid>/crash.txt (the exception, the module it hit, or the unloaded one, the thread and its
   name, the DM stack the exec_proc hook keeps, the procs of the last 2 s when the sampler runs) and dd.dmp (a minidump: WinDbg or
   Visual Studio, with byondcore.pdb if there's one). The crashed thread only wakes a writer thread that was started at arming and
   waits for it: a thread whose stack has overflowed has next to none left for writing files. The filter then hands the crash on to
   the filter that was there before, so BYOND and Windows still see it. A vectored handler (box_vectored) catches what the filter
   can't see: a thread running where no module is any more, and a fault inside one of our own DLLs. BYOND catches a fault on the
   game's thread (in a proc, or in a DLL a proc called) and stops the world: dd.exe stays open and idle in its message loop, nothing
   crashes and nothing is logged (checked 2026-12-02 with blackbox_check). The box then says "the world stopped", and every such
   fault also gets a line in <dir>/native_faults.txt. A __fastfail (a Rust panic across extern "C", a /GS check) ends the process
   without any handler: those leave nothing here. */

typedef BOOL (WINAPI *minidump_fn)(HANDLE, DWORD, HANDLE, MINIDUMP_TYPE, PMINIDUMP_EXCEPTION_INFORMATION, PMINIDUMP_USER_STREAM_INFORMATION,
	PMINIDUMP_CALLBACK_INFORMATION);
typedef void (NTAPI *unload_trace_fn)(PULONG *element_size, PULONG *element_count, PVOID *trace);
typedef HRESULT (WINAPI *thread_description_fn)(HANDLE, PWSTR *);
/* ntdll's record of a module that was unloaded (RTL_UNLOAD_EVENT_TRACE): the last 64 are kept */
struct unload_event { PVOID base; SIZE_T size; ULONG sequence; ULONG stamp; ULONG checksum; WCHAR name[32]; ULONG version[2]; };

static char box_dir[MAX_PATH];
static DWORD box_game_thread;
static minidump_fn box_minidump;
static unload_trace_fn box_unloads;
static thread_description_fn box_thread_name;
static LPTOP_LEVEL_EXCEPTION_FILTER box_previous;
static HANDLE box_go, box_done, box_writer_thread;
static DWORD box_writer_id;
static EXCEPTION_POINTERS *box_ex;
static DWORD box_tid;
static volatile LONG box_busy;
/* the fault was on the game's thread, where BYOND catches it and stops the world instead of crashing */
static volatile int box_world_stopped;
static char box_text[65536];
static size_t box_len;

static void box_put(const char *fmt, ...) {
	if(box_len >= sizeof box_text - 1)
		return;
	va_list args;
	va_start(args, fmt);
	int n = vsnprintf(box_text + box_len, sizeof box_text - box_len, fmt, args);
	va_end(args);
	if(n > 0)
		box_len += (size_t)n < sizeof box_text - box_len ? (size_t)n : sizeof box_text - box_len - 1;
}

static const char *exception_name(DWORD code) {
	switch(code) {
	case EXCEPTION_ACCESS_VIOLATION: return "access violation";
	case EXCEPTION_STACK_OVERFLOW: return "stack overflow";
	case EXCEPTION_INT_DIVIDE_BY_ZERO: return "integer divide by zero";
	case EXCEPTION_ILLEGAL_INSTRUCTION: return "illegal instruction";
	case EXCEPTION_PRIV_INSTRUCTION: return "privileged instruction";
	case EXCEPTION_IN_PAGE_ERROR: return "page error (the file behind the memory went away)";
	case EXCEPTION_BREAKPOINT: return "breakpoint";
	case 0xE06D7363: return "unhandled C++ exception";
	case 0xC0000374: return "heap corruption";
	case 0xC0000409: return "stack buffer overrun";
	default: return "exception";
	}
}

/* "module.dll+0x1234", "name.dll+0x1234 (unloaded)" or the bare address */
static void describe_address(const void *addr, char *out, size_t n) {
	HMODULE m;
	if(GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)addr, &m)) {
		char path[MAX_PATH];
		DWORD len = GetModuleFileNameA(m, path, sizeof path);
		const char *base = path;
		for(DWORD i = 0; i < len; i++)
			if(path[i] == '\\' || path[i] == '/')
				base = path + i + 1;
		snprintf(out, n, "%s+0x%X", len ? base : "?", (unsigned)((const char *)addr - (const char *)m));
		return;
	}
	if(box_unloads) {
		PULONG size = NULL, count = NULL;
		PVOID trace = NULL;
		box_unloads(&size, &count, &trace);
		trace = trace ? *(PVOID *)trace : NULL; /* it hands back where ntdll keeps its pointer to the list */
		if(size && count && trace && *size >= sizeof(struct unload_event))
			for(ULONG i = 0; i < *count && i < 64; i++) {
				struct unload_event *e = (struct unload_event *)((char *)trace + (size_t)i * *size);
				if(e->base && (const char *)addr >= (const char *)e->base && (const char *)addr < (const char *)e->base + e->size) {
					snprintf(out, n, "%.32ls+0x%X (unloaded)", e->name, (unsigned)((const char *)addr - (const char *)e->base));
					return;
				}
			}
	}
	snprintf(out, n, "0x%p (in no module)", addr);
}

static void write_box(void) {
	box_len = 0;
	EXCEPTION_RECORD *rec = box_ex ? box_ex->ExceptionRecord : NULL;
	SYSTEMTIME st;
	GetLocalTime(&st);
	char folder[MAX_PATH * 2];
	snprintf(folder, sizeof folder, "%s\\%04d-%02d-%02d_%02d-%02d-%02d_%lu", box_dir, st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute,
		st.wSecond, GetCurrentProcessId());
	CreateDirectoryA(box_dir, NULL);
	CreateDirectoryA(folder, NULL);

	char where[160] = "?";
	if(rec)
		describe_address(rec->ExceptionAddress, where, sizeof where);
	DWORD code = rec ? rec->ExceptionCode : 0;
	if(box_world_stopped)
		box_put("dd.exe's world stopped: %s (0x%08lX) at %s\r\nBYOND caught it on the game's thread: the world stops, dd.exe stays open and idle.\r\n",
			exception_name(code), code, where);
	else
		box_put("dd.exe crashed: %s (0x%08lX) at %s\r\n", exception_name(code), code, where);
	box_put("Time %04d-%02d-%02d %02d:%02d:%02d, BYOND build %d, process %lu\r\n", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
		byond_build, GetCurrentProcessId());
	if(rec && (code == EXCEPTION_ACCESS_VIOLATION || code == EXCEPTION_IN_PAGE_ERROR) && rec->NumberParameters >= 2) {
		ULONG_PTR how = rec->ExceptionInformation[0];
		box_put("It was %s 0x%p\r\n", how == 0 ? "reading" : (how == 1 ? "writing" : "running code at"), (void *)rec->ExceptionInformation[1]);
	}
	char thread_name[128] = "";
	if(box_thread_name) {
		HANDLE th = OpenThread(THREAD_QUERY_LIMITED_INFORMATION, FALSE, box_tid);
		PWSTR wname = NULL;
		if(th && SUCCEEDED(box_thread_name(th, &wname)) && wname) {
			snprintf(thread_name, sizeof thread_name, "%ls", wname);
			LocalFree(wname);
		}
		if(th)
			CloseHandle(th);
	}
	box_put("Thread %lu: %s%s%s%s\r\n", box_tid, box_tid == box_game_thread ? "the game's thread" : "not the game's thread", thread_name[0] ? " (\"" : "",
		thread_name, thread_name[0] ? "\")" : "");
	if(box_ex && box_ex->ContextRecord) {
		CONTEXT *c = box_ex->ContextRecord;
#ifdef _M_IX86
		box_put("Registers: eip %08lX esp %08lX ebp %08lX eax %08lX ecx %08lX edx %08lX\r\n", c->Eip, c->Esp, c->Ebp, c->Eax, c->Ecx, c->Edx);
#endif
	}

	/* the DM stack: written by the game's thread alone, read here without stopping it (when it isn't the one that crashed, it may be
	   running still: then this is where it was a moment ago) */
	box_put("\r\nDM stack of the game's thread, top first%s:\r\n", box_tid == box_game_thread ? "" : " (it wasn't the thread that crashed)");
	if(!hooked) {
		box_put("  (none: hippie_prof's hooks aren't in on this BYOND build)\r\n");
	} else {
		int d = depth;
		if(d > STACK_MAX)
			d = STACK_MAX;
		if(d <= 0)
			box_put("  (no proc running: %s)\r\n", phase_names[phase >= 0 && phase < PHASES ? phase : 0]);
		for(int i = d - 1, shown = 0; i >= 0 && shown < 60; i--, shown++)
			box_put("  %s\r\n", proc_name(shadow[i]));
		if(d > 60)
			box_put("  ... %d more below\r\n", d - 60);
	}

	/* what the sampler saw in the last 2 s: the procs on top, most first */
	if(sampling && proc_count) {
		static unsigned ids[512];
		static unsigned long long us[512];
		unsigned used = 0;
		unsigned long long idle = 0, all = 0;
		long long since = now_us() - 2000000;
		unsigned end = ring_pos;
		unsigned first = end > RING ? end - RING : 0;
		for(unsigned p = end; p > first; p--) {
			struct sample *s = &ring[(p - 1) % RING];
			if(s->at_us < since)
				break;
			all += s->dt_us;
			if(s->top >= proc_count) {
				idle += s->dt_us;
				continue;
			}
			unsigned k = 0;
			while(k < used && ids[k] != s->top)
				k++;
			if(k == used && used < 512) {
				ids[used] = s->top;
				us[used++] = 0;
			}
			if(k < used)
				us[k] += s->dt_us;
		}
		box_put("\r\nThe last 2 s on the game's thread (sampled): %.0f ms in procs, %.0f ms outside them\r\n", (all - idle) / 1000.0, idle / 1000.0);
		for(int shown = 0; shown < 10; shown++) {
			unsigned best = 0xFFFFFFFFu;
			for(unsigned k = 0; k < used; k++)
				if(us[k] && (best == 0xFFFFFFFFu || us[k] > us[best]))
					best = k;
			if(best == 0xFFFFFFFFu)
				break;
			box_put("  %7.1f ms  %s\r\n", us[best] / 1000.0, proc_name(ids[best]));
			us[best] = 0;
		}
	}

	/* the DLLs unloaded lately (ntdll keeps the last 64): a crash at an address in no module was most likely in one of these */
	if(box_unloads) {
		PULONG size = NULL, count = NULL;
		PVOID trace = NULL;
		box_unloads(&size, &count, &trace);
		trace = trace ? *(PVOID *)trace : NULL;
		if(size && count && trace && *size >= sizeof(struct unload_event)) {
			box_put("\r\nDLLs unloaded lately (ntdll's list: %lu kept, %lu bytes each):\r\n", *count, *size);
			for(ULONG i = 0; i < *count && i < 64; i++) {
				struct unload_event *e = (struct unload_event *)((char *)trace + (size_t)i * *size);
				if(e->base)
					box_put("  %.32ls at %p, %lu bytes, unload #%lu\r\n", e->name, e->base, (unsigned long)e->size, e->sequence);
			}
		}
	}

	char path[MAX_PATH * 2 + 16];
	int dumped = 0;
	if(box_minidump) {
		snprintf(path, sizeof path, "%s\\dd.dmp", folder);
		HANDLE f = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
		if(f != INVALID_HANDLE_VALUE) {
			MINIDUMP_EXCEPTION_INFORMATION mei;
			mei.ThreadId = box_tid;
			mei.ExceptionPointers = box_ex;
			mei.ClientPointers = FALSE;
			dumped = box_minidump(GetCurrentProcess(), GetCurrentProcessId(), f, (MINIDUMP_TYPE)(MiniDumpWithUnloadedModules | MiniDumpWithThreadInfo |
				MiniDumpWithIndirectlyReferencedMemory), box_ex ? &mei : NULL, NULL, NULL);
			CloseHandle(f);
		}
	}
	box_put("\r\nMinidump: %s\r\n", dumped ? "dd.dmp" : "couldn't be written");
	snprintf(path, sizeof path, "%s\\crash.txt", folder);
	HANDLE f = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
	if(f != INVALID_HANDLE_VALUE) {
		DWORD written;
		WriteFile(f, box_text, (DWORD)box_len, &written, NULL);
		FlushFileBuffers(f);
		CloseHandle(f);
	}
}

static DWORD WINAPI box_writer(LPVOID unused) {
	(void)unused;
	for(;;) {
		WaitForSingleObject(box_go, INFINITE);
		write_box();
		SetEvent(box_done);
	}
}

/* Has the writer thread write the box for this crash: once per process, and never for the writer itself (a crash while writing
   would wait for itself) */
static void box_record(EXCEPTION_POINTERS *ex, int world_stopped) {
	if(GetCurrentThreadId() != box_writer_id && InterlockedExchange(&box_busy, 1) == 0) {
		box_world_stopped = world_stopped;
		box_ex = ex;
		box_tid = GetCurrentThreadId();
		SetEvent(box_go);
		WaitForSingleObject(box_done, 60000);
	}
}

static LONG WINAPI box_filter(EXCEPTION_POINTERS *ex) {
	box_record(ex, 0);
	return box_previous ? box_previous(ex) : EXCEPTION_CONTINUE_SEARCH;
}

/* Where BYOND itself and Windows live: a fault in their code is theirs to handle */
static char byond_bin[MAX_PATH], windows_dir[MAX_PATH];
static volatile LONG faults_logged;

static int starts_with_ci(const char *s, const char *prefix) {
	return prefix[0] && !_strnicmp(s, prefix, strlen(prefix));
}

/* Whether a module is one of ours: not BYOND's, not Windows' */
static int our_module(HMODULE m) {
	char path[MAX_PATH];
	DWORD len = GetModuleFileNameA(m, path, sizeof path);
	return len && !starts_with_ci(path, byond_bin) && !starts_with_ci(path, windows_dir);
}

/* One line in <dir>/native_faults.txt for a fault inside one of our own DLLs, with the DM stack: on the game's thread BYOND stops
   the world without a word, so this is the only trace of it in the logs. The first 50 a process. */
static void log_native_fault(EXCEPTION_POINTERS *ex) {
	if(InterlockedIncrement(&faults_logged) > 50)
		return;
	char path[MAX_PATH];
	char where[160], line[1400];
	describe_address(ex->ExceptionRecord->ExceptionAddress, where, sizeof where);
	SYSTEMTIME st;
	GetLocalTime(&st);
	int o = snprintf(line, sizeof line, "%04d-%02d-%02d %02d:%02d:%02d.%03d %s (0x%08lX) at %s, thread %lu%s; DM:", st.wYear, st.wMonth, st.wDay,
		st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, exception_name(ex->ExceptionRecord->ExceptionCode), ex->ExceptionRecord->ExceptionCode, where,
		GetCurrentThreadId(), GetCurrentThreadId() == box_game_thread ? " (the game's)" : "");
	if(hooked) {
		int d = depth;
		if(d > STACK_MAX)
			d = STACK_MAX;
		for(int i = d - 1, shown = 0; i >= 0 && shown < 8 && o > 0 && o < (int)sizeof line - 80; i--, shown++)
			o += snprintf(line + o, sizeof line - o, "%s %s", shown ? " <" : "", proc_name(shadow[i]));
	}
	if(o > 0 && o < (int)sizeof line - 3)
		o += snprintf(line + o, sizeof line - o, "\r\n");
	CreateDirectoryA(box_dir, NULL);
	snprintf(path, sizeof path, "%s\\native_faults.txt", box_dir);
	HANDLE f = CreateFileA(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
	if(f != INVALID_HANDLE_VALUE) {
		DWORD written;
		WriteFile(f, line, (DWORD)strlen(line), &written, NULL);
		CloseHandle(f);
	}
}

/* Runs first, for every exception, handled later or not. It acts on two kinds of fault only:
   - code run where no module is and nothing executable is (a thread left in a DLL BYOND unloaded, a jump through a dead pointer):
     always fatal, and the top-level filter never hears of it when the thread's handler chain points into the freed DLL (the
     dashboard on 2026-12-02 died that way with the filter set). It writes the box.
   - a fault inside one of our DLLs: a line in native_faults.txt, and the box (on the game's thread BYOND stops the world quietly;
     on another thread it's a crash).
   Everything else goes on as if this weren't here: BYOND's own faults are BYOND's to handle. */
static LONG CALLBACK box_vectored(EXCEPTION_POINTERS *ex) {
	DWORD code = ex->ExceptionRecord->ExceptionCode;
	if(code != EXCEPTION_ACCESS_VIOLATION && code != EXCEPTION_ILLEGAL_INSTRUCTION && code != EXCEPTION_INT_DIVIDE_BY_ZERO)
		return EXCEPTION_CONTINUE_SEARCH;
	const void *at = ex->ExceptionRecord->ExceptionAddress;
	HMODULE m;
	if(GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)at, &m)) {
		if(our_module(m)) {
			log_native_fault(ex);
			box_record(ex, GetCurrentThreadId() == box_game_thread);
		}
		return EXCEPTION_CONTINUE_SEARCH;
	}
	MEMORY_BASIC_INFORMATION mbi;
	if(VirtualQuery(at, &mbi, sizeof mbi) && mbi.State == MEM_COMMIT &&
		(mbi.Protect & (PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)))
		return EXCEPTION_CONTINUE_SEARCH; /* code of our own making (the hooks' trampolines) */
	box_record(ex, 0);
	return EXCEPTION_CONTINUE_SEARCH;
}

static void json_text(char *out, size_t n, const char *s) {
	size_t o = 0;
	for(; *s && o + 3 < n; s++) {
		if(*s == '"' || *s == '\\') {
			out[o++] = '\\';
			out[o++] = *s;
		} else if((unsigned char)*s >= 0x20) {
			out[o++] = *s;
		}
	}
	out[o] = 0;
}

/* The newest crash folder in box_dir nobody's been told of: its name and crash.txt's first line, and marks it told ("reported") */
static void unreported_crash(char *name, size_t name_n, char *line, size_t line_n) {
	name[0] = line[0] = 0;
	char pattern[MAX_PATH + 4];
	snprintf(pattern, sizeof pattern, "%s\\*", box_dir);
	WIN32_FIND_DATAA fd;
	HANDLE h = FindFirstFileA(pattern, &fd);
	if(h == INVALID_HANDLE_VALUE)
		return;
	char newest[MAX_PATH] = "";
	do {
		if((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && fd.cFileName[0] != '.' && strcmp(fd.cFileName, newest) > 0)
			strncpy(newest, fd.cFileName, sizeof newest - 1);
	} while(FindNextFileA(h, &fd));
	FindClose(h);
	if(!newest[0])
		return;
	char path[MAX_PATH * 2 + 32];
	snprintf(path, sizeof path, "%s\\%s\\reported", box_dir, newest);
	if(GetFileAttributesA(path) != INVALID_FILE_ATTRIBUTES)
		return;
	HANDLE mark = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
	if(mark != INVALID_HANDLE_VALUE)
		CloseHandle(mark);
	snprintf(name, name_n, "%s/%s", box_dir, newest);
	snprintf(path, sizeof path, "%s\\%s\\crash.txt", box_dir, newest);
	FILE *txt = fopen(path, "rb");
	if(txt) {
		if(fgets(line, (int)line_n, txt)) {
			size_t l = strlen(line);
			while(l && (line[l - 1] == '\n' || line[l - 1] == '\r'))
				line[--l] = 0;
		}
		fclose(txt);
	}
}

/* blackbox [dir]: arms the black box (data/crashes by default), from the game's thread. Call it at every world start: it re-arms if
   something replaced the filter, and it says which crash, if any, came before:
   {"armed":1,"stack":"on"|"off: why","last":"data/crashes/<folder>"|"","summary":"crash.txt's first line"} */
EXPORT const char *blackbox(int n, char **v) {
	static char msg[2048];
	const char *dir = (n >= 1 && v && v[0] && v[0][0]) ? v[0] : "data/crashes";
	strncpy(box_dir, dir, sizeof box_dir - 1);
	for(char *c = box_dir; *c; c++)
		if(*c == '/')
			*c = '\\';
	box_game_thread = GetCurrentThreadId();
	if(!box_writer_thread) {
		/* the filter and the writer live in this DLL: it must outlive every world (BYOND unloads call_ext DLLs at world close) */
		HMODULE self;
		GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN, (LPCSTR)blackbox, &self);
		HMODULE dbghelp = LoadLibraryA("dbghelp.dll");
		box_minidump = dbghelp ? (minidump_fn)GetProcAddress(dbghelp, "MiniDumpWriteDump") : NULL;
		box_unloads = (unload_trace_fn)GetProcAddress(GetModuleHandleA("ntdll.dll"), "RtlGetUnloadEventTraceEx");
		box_thread_name = (thread_description_fn)GetProcAddress(GetModuleHandleA("kernel32.dll"), "GetThreadDescription");
		box_go = CreateEventA(NULL, FALSE, FALSE, NULL);
		box_done = CreateEventA(NULL, FALSE, FALSE, NULL);
		box_writer_thread = CreateThread(NULL, 64 * 1024, box_writer, NULL, 0, &box_writer_id);
		HMODULE core = GetModuleHandleA("byondcore.dll");
		DWORD len = core ? GetModuleFileNameA(core, byond_bin, sizeof byond_bin) : 0;
		while(len && byond_bin[len - 1] != '\\' && byond_bin[len - 1] != '/')
			byond_bin[--len] = 0;
		GetWindowsDirectoryA(windows_dir, sizeof windows_dir);
		AddVectoredExceptionHandler(1, box_vectored);
	}
	LPTOP_LEVEL_EXCEPTION_FILTER was = SetUnhandledExceptionFilter(box_filter);
	if(was != box_filter)
		box_previous = was;
	const char *hook_err = ensure_hooked();
	char last[MAX_PATH * 2], line[512], last_json[MAX_PATH * 2], line_json[600], err_json[200];
	unreported_crash(last, sizeof last, line, sizeof line);
	json_text(last_json, sizeof last_json, last);
	json_text(line_json, sizeof line_json, line);
	json_text(err_json, sizeof err_json, hook_err ? hook_err : "");
	snprintf(msg, sizeof msg, "{\"armed\":%d,\"stack\":\"%s%s\",\"last\":\"%s\",\"summary\":\"%s\"}", box_writer_thread ? 1 : 0, hook_err ? "off: " : "on",
		err_json, last_json, line_json);
	return msg;
}

/* ---- the census and the reference finder: BYOND's own object tables, read from the game's thread ----
   byondcore keeps each kind of thing in an array of record pointers (an empty slot is null), found on 516.1689 from its own
   reference check (1017A070, behind Byond_TestRef) and checked in a test world on 2026-12-02:
     datum record: +00 type id, +04 its override list (vars set away from the type's default) {entries, u16 count}
     obj, mob record: +00/+04 loc, +30 override list, +40 type id
     area record: +00 type id, +28 override list; image record: +04 type id, +08 override list
     override entry, 16 bytes: +04 the var's name (a string id), +08 type byte, +0C value
     list record: +00 elements (8 bytes each: type byte, value), +04 the association tree's root, +0C length
       tree node: +00 key type, +04 key, +08 value type, +0C value, +10 left, +14 right
     type table: 0x98-byte records, +00 the path's string id
     globals: 8-byte values and their count (the names aren't beside them: DM names a global from global.vars)
   Read on the game's thread (DM calls these), so nothing moves while they look. Other builds are refused: the layouts are this
   build's. What they can't see: a sleeping proc's src, args and locals (the sleep queue is array 0x42F410, head 0x42E918, end
   0x42E91C, wake time at +8C, but where a frame keeps its locals wasn't found, 2026-12-02), walk(), turfs' vars, and anything BYOND
   holds inside itself. */

struct census_build { int build; unsigned datums, objs, mobs, lists, areas, images, clients, types, globals, global_count; };
static const struct census_build census_builds[] = {
	{1689, 0x431BB0, 0x431BA0, 0x431B98, 0x431CB4, 0x431BA8, 0x431B64, 0x4304C4, 0x431BC8, 0x431C9C, 0x431CA4},
	{1694, 0x431BF0, 0x431BE0, 0x431BD8, 0x431CF0, 0x431BE8, 0x431BA4, 0x430504, 0x431C08, 0x431CDC, 0x431CE4}, /* same layouts: census_check passed, 2026-12-26 */
};
#define TYPE_RECORD 0x98
enum { KIND_DATUM, KIND_OBJ, KIND_MOB, KIND_AREA, KIND_IMAGE, KINDS_WITH_VARS };

static const struct census_build *census_layout(void) {
	init_once();
	if(!byond_strings) {
		/* the string table comes from find_byond(); without hooks (an unknown build) there's no layout either */
		if(ensure_hooked())
			return NULL;
	}
	for(unsigned i = 0; i < sizeof(census_builds) / sizeof(census_builds[0]); i++)
		if(census_builds[i].build == byond_build)
			return &census_builds[i];
	return NULL;
}

/* one of BYOND's tables: the record pointers and how many slots */
static void **census_table(unsigned rva, unsigned *count) {
	char *core = (char *)GetModuleHandleA("byondcore.dll");
	*count = *(unsigned *)(core + rva + 4);
	return *(void ***)(core + rva);
}

static const char *string_of(unsigned id) {
	if(id >= *byond_strings_len)
		return "?";
	struct string *s = (*byond_strings)[id];
	return s && s->data ? s->data : "?";
}

static const char *type_path(const struct census_build *b, unsigned type_id) {
	unsigned count;
	char *types = (char *)census_table(b->types, &count);
	if(type_id >= count || !types)
		return "?";
	return string_of(*(unsigned *)(types + (size_t)type_id * TYPE_RECORD));
}

static unsigned kind_table(const struct census_build *b, int kind) {
	switch(kind) {
	case KIND_DATUM: return b->datums;
	case KIND_OBJ: return b->objs;
	case KIND_MOB: return b->mobs;
	case KIND_AREA: return b->areas;
	default: return b->images;
	}
}
static const unsigned char kind_ref_type[KINDS_WITH_VARS] = {0x21, 0x02, 0x03, 0x04, 0x0D};
static const char *const kind_names[KINDS_WITH_VARS] = {"datum", "obj", "mob", "area", "image"};
static const unsigned char kind_type_at[KINDS_WITH_VARS] = {0x00, 0x40, 0x40, 0x00, 0x04};
static const unsigned char kind_vars_at[KINDS_WITH_VARS] = {0x04, 0x30, 0x30, 0x28, 0x08};
static int kind_of_ref_type(unsigned char t) {
	for(int k = 0; k < KINDS_WITH_VARS; k++)
		if(kind_ref_type[k] == t)
			return k;
	return -1;
}
static unsigned record_type(int kind, const char *rec) {
	return *(const unsigned *)(rec + kind_type_at[kind]);
}
static const unsigned *record_overrides(int kind, const char *rec, unsigned *count) {
	const char *at = rec + kind_vars_at[kind];
	*count = *(const unsigned short *)(at + 4);
	return *(const unsigned *const *)at;
}

static int cmp_counts(const void *a, const void *b) {
	unsigned x = ((const unsigned *)a)[1], y = ((const unsigned *)b)[1];
	return y > x ? 1 : (y < x ? -1 : 0);
}

/* census [top]: how many datums, objs, mobs, areas and images there are of each type (the top ones, 100 by default), and how many
   lists and clients; each type with its newest thing, for refs: {"ms":..,"datum":N,"obj":N,"mob":N,"list":N,"list_elements":N,"image":N,"area":N,"client":N,
   "types":[["/path",count,"[0x21000123]"],...]} */
EXPORT const char *census(int n, char **v) {
	const struct census_build *b = census_layout();
	if(!b)
		return "{\"error\":\"census: unsupported BYOND build\"}";
	int top = (n >= 1 && v && v[0]) ? atoi(v[0]) : 100;
	if(top < 1)
		top = 1;
	long long started = now_us();
	unsigned type_count;
	census_table(b->types, &type_count);
	unsigned *per_type = (unsigned *)calloc(type_count + 1, sizeof(unsigned));
	/* the newest of each type: the last one met in a table walked in id order (its ref type in the top byte) */
	unsigned *newest = (unsigned *)calloc(type_count + 1, sizeof(unsigned));
	unsigned long long totals[KINDS_WITH_VARS] = {0};
	for(int kind = 0; kind < KINDS_WITH_VARS; kind++) {
		unsigned count;
		void **table = census_table(kind_table(b, kind), &count);
		for(unsigned id = 0; table && id < count; id++) {
			const char *rec = (const char *)table[id];
			if(!rec)
				continue;
			totals[kind]++;
			unsigned t = record_type(kind, rec);
			per_type[t < type_count ? t : type_count]++;
			newest[t < type_count ? t : type_count] = ((unsigned)kind_ref_type[kind] << 24) | id;
		}
	}
	unsigned long long lists = 0, list_elements = 0;
	unsigned count;
	void **table = census_table(b->lists, &count);
	for(unsigned id = 0; table && id < count; id++)
		if(table[id]) {
			lists++;
			list_elements += *(const unsigned *)((const char *)table[id] + 0x0C);
		}
	unsigned long long clients_on = 0;
	{
		char *core = (char *)GetModuleHandleA("byondcore.dll");
		unsigned short clients = *(unsigned short *)(core + b->clients + 4);
		void **ctab = *(void ***)(core + b->clients);
		for(unsigned id = 0; ctab && id < clients; id++)
			clients_on += ctab[id] != NULL;
	}
	/* the top types */
	unsigned used = 0;
	for(unsigned t = 0; t < type_count; t++)
		used += per_type[t] != 0;
	unsigned *pairs = (unsigned *)malloc(sizeof(unsigned) * 2 * (used + 1));
	unsigned k = 0;
	for(unsigned t = 0; t < type_count; t++)
		if(per_type[t]) {
			pairs[k * 2] = t;
			pairs[k * 2 + 1] = per_type[t];
			k++;
		}
	qsort(pairs, k, sizeof(unsigned) * 2, cmp_counts);
	struct buf out = {0};
	char num[256];
	snprintf(num, sizeof num, "{\"ms\":%.1f,\"datum\":%llu,\"obj\":%llu,\"mob\":%llu,\"list\":%llu,\"list_elements\":%llu,\"image\":%llu,\"area\":%llu,\"client\":%llu,\"types\":[",
		(now_us() - started) / 1000.0, totals[KIND_DATUM], totals[KIND_OBJ], totals[KIND_MOB], lists, list_elements, totals[KIND_IMAGE], totals[KIND_AREA], clients_on);
	put(&out, num);
	for(unsigned i = 0; i < k && i < (unsigned)top; i++) {
		put(&out, i ? ",[" : "[");
		put_name(&out, type_path(b, pairs[i * 2]));
		snprintf(num, sizeof num, ",%u,\"[0x%x]\"]", pairs[i * 2 + 1], newest[pairs[i * 2]]);
		put(&out, num);
	}
	put(&out, "]}");
	free(pairs);
	free(per_type);
	free(newest);
	return finish(&out);
}

/* what refs() found; target: which of the wanted things it holds */
struct ref_hit { unsigned char kind; unsigned char holder_type; unsigned short target; unsigned holder; unsigned what; }; /* kind: 0 var, 1 list element, 2 list key, 3 list value, 4 global */
#define REF_HITS_MAX 64
#define REF_UP_MAX 512

/* What a pass looks for: things of one type, by id (one, or the lists that held the first pass's thing) */
struct wanted { unsigned char type; unsigned n; unsigned ids[REF_HITS_MAX]; unsigned short slots[256]; };

static void want(struct wanted *w, unsigned id) {
	for(unsigned i = 0; i < w->n; i++)
		if(w->ids[i] == id)
			return;
	if(w->n >= REF_HITS_MAX)
		return;
	w->ids[w->n] = id;
	unsigned h = (id * 2654435761u) >> 24;
	while(w->slots[h])
		h = (h + 1) & 255;
	w->slots[h] = (unsigned short)(w->n + 1);
	w->n++;
}

/* Which wanted thing a value is, or -1 */
static int wanted_index(const struct wanted *w, unsigned type_byte, unsigned value) {
	if((unsigned char)type_byte != w->type)
		return -1;
	if(w->n == 1)
		return value == w->ids[0] ? 0 : -1;
	unsigned h = (value * 2654435761u) >> 24;
	while(w->slots[h]) {
		if(w->ids[w->slots[h] - 1] == value)
			return w->slots[h] - 1;
		h = (h + 1) & 255;
	}
	return -1;
}

#define REF_HIT(K, HT, HOLDER, WHAT, T) do { hits[n].kind = (K); hits[n].holder_type = (HT); hits[n].holder = (HOLDER); \
	hits[n].what = (WHAT); hits[n].target = (unsigned short)(T); n++; } while(0)

/* Everything that holds any of the wanted things: vars of datums, objs and mobs, list elements, keys and values, globals */
static unsigned find_holders(const struct census_build *b, const struct wanted *w, struct ref_hit *hits, unsigned max) {
	unsigned n = 0;
	int t;
	for(int kind = 0; kind < KINDS_WITH_VARS; kind++) {
		unsigned count;
		void **table = census_table(kind_table(b, kind), &count);
		for(unsigned id = 0; table && id < count && n < max; id++) {
			const char *rec = (const char *)table[id];
			if(!rec)
				continue;
			unsigned vars;
			const unsigned *e = record_overrides(kind, rec, &vars);
			for(unsigned i = 0; e && i < vars && n < max; i++)
				if((t = wanted_index(w, e[i * 4 + 2], e[i * 4 + 3])) >= 0)
					REF_HIT(0, kind_ref_type[kind], id, e[i * 4 + 1], t);
		}
	}
	unsigned count;
	void **lists = census_table(b->lists, &count);
	for(unsigned id = 0; lists && id < count && n < max; id++) {
		const char *rec = (const char *)lists[id];
		if(!rec)
			continue;
		const unsigned *elems = *(const unsigned *const *)rec;
		unsigned length = *(const unsigned *)(rec + 0x0C);
		for(unsigned i = 0; elems && i < length && n < max; i++)
			if((t = wanted_index(w, elems[i * 2], elems[i * 2 + 1])) >= 0)
				REF_HIT(1, 0x0F, id, i + 1, t);
		/* the associations: a tree walked with a small stack of our own (it's balanced: depth ~2 log2 n) */
		const unsigned *stack[96];
		int top = 0;
		const unsigned *node = *(const unsigned *const *)(rec + 0x04);
		if(node)
			stack[top++] = node;
		while(top > 0 && n < max) {
			node = stack[--top];
			if((t = wanted_index(w, node[2], node[3])) >= 0)
				REF_HIT(3, 0x0F, id, 0, t);
			else if((t = wanted_index(w, node[0], node[1])) >= 0)
				REF_HIT(2, 0x0F, id, 0, t);
			for(int side = 4; side <= 5; side++)
				if(node[side] && top < 96)
					stack[top++] = (const unsigned *)node[side];
		}
	}
	char *core = (char *)GetModuleHandleA("byondcore.dll");
	const unsigned *globals = *(const unsigned *const *)(core + b->globals);
	unsigned global_count = *(const unsigned *)(core + b->global_count);
	for(unsigned i = 0; globals && i < global_count && n < max; i++)
		if((t = wanted_index(w, globals[i * 2], globals[i * 2 + 1])) >= 0)
			REF_HIT(4, 0, i, 0, t);
	return n;
}

static void put_ref(struct buf *out, unsigned char type, unsigned id) {
	char num[32];
	snprintf(num, sizeof num, "\"[0x%x]\"", ((unsigned)type << 24) | id);
	put(out, num);
}

static void put_hit(struct buf *out, const struct census_build *b, const struct ref_hit *h) {
	static const char *const how[] = {"var", "element", "key", "value", "global"};
	char num[64];
	put(out, "{\"how\":\"");
	put(out, how[h->kind]);
	put(out, "\",\"by\":");
	if(h->kind == 4) {
		/* which global: DM names it (hippie_refs() looks through global.vars for what it holds), since the name table beside the
		   values doesn't line up with them */
		snprintf(num, sizeof num, "\"global #%u\"", h->holder);
		put(out, num);
	} else {
		put_ref(out, h->holder_type, h->holder);
	}
	if(h->kind == 0) {
		int kind = kind_of_ref_type(h->holder_type);
		unsigned count;
		void **table = census_table(kind_table(b, kind), &count);
		put(out, ",\"type\":");
		put_name(out, h->holder < count && table[h->holder] ? type_path(b, record_type(kind, (const char *)table[h->holder])) : "?");
		put(out, ",\"var\":");
		put_name(out, string_of(h->what));
	} else if(h->kind == 1) {
		snprintf(num, sizeof num, ",\"index\":%u", h->what);
		put(out, num);
	}
}

/* refs <ref> [max]: everything that holds the thing with that \ref ("[0x21000005]"): vars of datums, objs, mobs, areas and images, list elements,
   keys and values, globals. A list that holds it is followed one step: what holds that list ("held_by"; none found means a proc's
   locals, walk(), or BYOND itself). {"ms":..,"hits":[{"how":"var","by":"[0x21000003]","type":"/datum/x","var":"thing"},
   {"how":"element","by":"[0xf000012]","index":3,"held_by":[...]},...]} */
EXPORT const char *refs(int n, char **v) {
	const struct census_build *b = census_layout();
	if(!b)
		return "{\"error\":\"refs: unsupported BYOND build\"}";
	if(n < 1 || !v || !v[0] || strncmp(v[0], "[0x", 3))
		return "{\"error\":\"refs: give a \\\\ref, [0x...]\"}";
	unsigned ref = (unsigned)strtoul(v[0] + 3, NULL, 16);
	unsigned max = (n >= 2 && v[1]) ? (unsigned)atoi(v[1]) : 32;
	if(max < 1 || max > REF_HITS_MAX)
		max = REF_HITS_MAX;
	long long started = now_us();
	static struct ref_hit hits[REF_HITS_MAX], up[REF_UP_MAX];
	static struct wanted first, lists;
	memset(&first, 0, sizeof first);
	memset(&lists, 0, sizeof lists);
	first.type = (unsigned char)(ref >> 24);
	want(&first, ref & 0xFFFFFF);
	unsigned found = find_holders(b, &first, hits, max);
	/* the lists that hold it, all looked for in one more pass */
	lists.type = 0x0F;
	for(unsigned i = 0; i < found; i++)
		if(hits[i].holder_type == 0x0F)
			want(&lists, hits[i].holder);
	unsigned ups = lists.n ? find_holders(b, &lists, up, REF_UP_MAX) : 0;
	struct buf out = {0};
	char num[64];
	put(&out, "{\"hits\":[");
	for(unsigned i = 0; i < found; i++) {
		put(&out, i ? "," : "");
		put_hit(&out, b, &hits[i]);
		if(hits[i].holder_type == 0x0F) {
			put(&out, ",\"held_by\":[");
			unsigned shown = 0;
			for(unsigned j = 0; j < ups && shown < 16; j++)
				if(lists.ids[up[j].target] == hits[i].holder) {
					put(&out, shown++ ? "," : "");
					put_hit(&out, b, &up[j]);
					put(&out, "}");
				}
			put(&out, "]");
		}
		put(&out, "}");
	}
	snprintf(num, sizeof num, "],\"ms\":%.1f}", (now_us() - started) / 1000.0);
	put(&out, num);
	return finish(&out);
}

/* status: what it's done */
EXPORT const char *status(int n, char **v) {
	(void)n; (void)v;
	static char msg[256];
	snprintf(msg, sizeof msg, "{\"hooked\":%d,\"sampling\":%d,\"build\":%d,\"procs\":%u,\"samples\":%llu,\"seconds\":%.3f,\"depth\":%d}",
		hooked, (int)sampling, byond_build, proc_count, samples, sampled_us / 1e6, (int)depth);
	return msg;
}
