/* SPDX-License-Identifier: CC0-1.0
 * Newly authored validation helper; Linux x86-64, real libasound parser.
 * No UCM set/reset/reload or PCM operation is used.
 */
#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <alsa/use-case.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <ucontext.h>
#include <unistd.h>

static volatile sig_atomic_t denied;
static unsigned int optional_queries, missing_queries;
static unsigned int optional_seen;
static const char *model;
static int missing;

static void trap(int sig, siginfo_t *info, void *context)
{
	(void)sig;
	(void)info;
	denied++;
	((ucontext_t *)context)->uc_mcontext.gregs[REG_RAX] = -EPERM;
}

/* ALSA control ioctl numbers encode structure sizes; use the installed ABI.
 * Only these read-only requests pass. All other ioctls, including control
 * write/add/remove/replace/TLV commands and PCM ioctls, trap before dispatch.
 */
#define READ_IOCTL(n) \
	BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (n), 0, 1), \
	BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
static int guard(void)
{
	struct sigaction sa = {.sa_sigaction = trap, .sa_flags = SA_SIGINFO};
	struct sock_filter code[] = {
		BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
		BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
		BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, 0x40000000, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_execve, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_execveat, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_clone, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_clone3, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_fork, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_vfork, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_ioctl, 1, 0),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
		BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[1])),
		READ_IOCTL(_IOR('U', 0x00, int)),
		READ_IOCTL(_IOC(_IOC_READ, 'U', 0x01, snd_ctl_card_info_sizeof())),
		READ_IOCTL(_IOC(_IOC_READ | _IOC_WRITE, 'U', 0x10, snd_ctl_elem_list_sizeof())),
		READ_IOCTL(_IOC(_IOC_READ | _IOC_WRITE, 'U', 0x11, snd_ctl_elem_info_sizeof())),
		READ_IOCTL(_IOC(_IOC_READ | _IOC_WRITE, 'U', 0x12, snd_ctl_elem_value_sizeof())),
		READ_IOCTL(_IOC(_IOC_READ | _IOC_WRITE, 'U', 0x1a, 8)),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
	};
	struct sock_fprog program = {
		.len = (unsigned short)(sizeof(code) / sizeof(code[0])), .filter = code
	};
	sigemptyset(&sa.sa_mask);
	if (sigaction(SIGSYS, &sa, NULL) ||
	    prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) ||
	    prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program))
		return -1;
	return 0;
}

/* Dynamic interposition is deliberately narrow, not a fake ALSA card. */
static int guarded_open(int dir, const char *path, int flags)
{
	if (strstr(path, "/dev/snd/pcm") || (flags & (O_ACCMODE | O_CREAT | O_TRUNC | O_APPEND))) {
		denied++;
		errno = EPERM;
		return -1;
	}
	return (int)syscall(SYS_openat, dir, path, flags, 0);
}

int open(const char *path, int flags, ...)
{
	return guarded_open(AT_FDCWD, path, flags);
}

int open64(const char *path, int flags, ...)
{
	return guarded_open(AT_FDCWD, path, flags);
}

int openat(int dir, const char *path, int flags, ...)
{
	return guarded_open(dir, path, flags);
}

int openat64(int dir, const char *path, int flags, ...)
{
	return guarded_open(dir, path, flags);
}

int snd_ctl_open(snd_ctl_t **ctl, const char *name, int mode)
{
	int (*real_open)(snd_ctl_t **, const char *, int) = dlsym(RTLD_NEXT, "snd_ctl_open");
	return real_open(ctl, name, mode | SND_CTL_READONLY);
}

int snd_pcm_open(snd_pcm_t **pcm, const char *name, snd_pcm_stream_t stream, int mode)
{
	(void)pcm; (void)name; (void)stream; (void)mode;
	denied++;
	return -EPERM;
}

int snd_pcm_open_lconf(snd_pcm_t **pcm, const char *name, snd_pcm_stream_t stream,
		      int mode, snd_config_t *config)
{
	(void)config;
	return snd_pcm_open(pcm, name, stream, mode);
}

const char *snd_ctl_card_info_get_longname(const snd_ctl_card_info_t *info)
{
	const char *(*real_get)(const snd_ctl_card_info_t *) =
		dlsym(RTLD_NEXT, "snd_ctl_card_info_get_longname");
	if (model && strcmp(snd_ctl_card_info_get_driver(info), "amd-soundwire") == 0)
		return model;
	return real_get(info);
}

int snd_ctl_elem_info(snd_ctl_t *ctl, snd_ctl_elem_info_t *info)
{
	int (*real_info)(snd_ctl_t *, snd_ctl_elem_info_t *) =
		dlsym(RTLD_NEXT, "snd_ctl_elem_info");
	const char *name = snd_ctl_elem_info_get_name(info);
	const char *gates[] = {
		"Left Spk Switch", "Left Spk2 Switch",
		"Right Spk Switch", "Right Spk2 Switch"
	};
	int optional = 0;
	for (size_t i = 0; i < sizeof(gates) / sizeof(gates[0]); i++) {
		if (!strcmp(name, gates[i])) {
			optional = 1;
			optional_seen |= 1U << i;
		}
	}
	if (optional) {
		optional_queries++;
		if (missing) {
			missing_queries++;
			printf("control_info name=%s result=%d forced=1\n", name, -ENOENT);
			return -ENOENT;
		}
	}
	int rc = real_info(ctl, info);
	if (optional)
		printf("control_info name=%s result=%d forced=0\n", name, rc);
	return rc;
}

static int contains(snd_use_case_mgr_t *mgr, const char *key, const char *expected)
{
	const char **list = NULL;
	int n = snd_use_case_get_list(mgr, key, &list), found = 0;
	if (n < 0)
		return 1;
	for (int i = 0; i + 1 < n; i += 2) {
		printf("%s: %s\n", key, list[i]);
		if (!strcmp(list[i], expected))
			found = 1;
	}
	snd_use_case_free_list(list, n);
	return !found;
}

static int value(snd_use_case_mgr_t *mgr, const char *key, const char *expected,
		 int suffix)
{
	const char *text = NULL;
	int rc = snd_use_case_get(mgr, key, &text);
	if (rc < 0) {
		fprintf(stderr, "%s: %s\n", key, snd_strerror(rc));
		return 1;
	}
	printf("%s=%s\n", key, text);
	size_t len = strlen(text), want = strlen(expected);
	int bad = strstr(text, "${") != NULL ||
		  (suffix ? len < want || strcmp(text + len - want, expected) :
			    strcmp(text, expected));
	free((void *)text);
	return bad;
}

int main(int argc, char **argv)
{
	snd_use_case_mgr_t *mgr = NULL;
	if (argc == 2 && !strcmp(argv[1], "--guard-selftest")) {
		if (guard())
			return 2;
		/* Invalid fd/path: even a broken filter cannot touch hardware. */
		for (unsigned int n = 0x13; n <= 0x1c; n++) {
			if (n == 0x1a)
				continue;
			errno = 0;
			if (syscall(SYS_ioctl, -1, _IOC(_IOC_READ | _IOC_WRITE, 'U', n, 8), 0) != -1 ||
			    errno != EPERM)
				return 1;
		}
		if (syscall(SYS_execve, "/nonexistent/px13-guard", NULL, NULL) != -1 ||
		    errno != EPERM ||
		    snd_pcm_open(NULL, "guard-selftest", SND_PCM_STREAM_PLAYBACK, 0) != -EPERM ||
		    open("/dev/snd/pcm-guard-nonexistent", O_RDONLY) != -1 || errno != EPERM)
			return 1;
		printf("PASS: guard denied=%d (ioctl mutation classes, exec, PCM)\n", denied);
		return denied == 12 ? 0 : 1;
	}
	int stock = argc == 3 && !strcmp(argv[2], "--stock");
	if ((!stock && argc != 4) || !getenv("ALSA_CONFIG_UCM2")) {
		fprintf(stderr, "usage: ALSA_CONFIG_UCM2=STAGED ucm-query CARD {--stock|EA|EAC real|missing}\n");
		return 2;
	}
	if (!stock) {
		if (strcmp(argv[2], "EA") && strcmp(argv[2], "EAC"))
			return 2;
		model = !strcmp(argv[2], "EA") ?
			"ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EA-1.0-HN7306EA" :
			"ASUSTeKCOMPUTERINC.-ProArtPX13HN7306EAC-1.0-HN7306EAC";
		missing = !strcmp(argv[3], "missing");
	}
	if (guard()) {
		perror("seccomp guard");
		return 2;
	}
	int rc = snd_use_case_mgr_open(&mgr, argv[1]);
	int open_failed = rc < 0;
	int bad = rc < 0;
	if (bad)
		fprintf(stderr, "open: %s\n", snd_strerror(rc));
	else {
		bad |= contains(mgr, "_verbs", "HiFi");
		const char *devices[] = {"Speaker", "Mic", "Headphones", "Headset"};
		for (size_t i = 0; i < sizeof(devices) / sizeof(devices[0]); i++)
			bad |= contains(mgr, "_devices/HiFi", devices[i]);
		bad |= value(mgr, "=PlaybackPCM/Speaker/HiFi", ",2", 1);
		bad |= value(mgr, "=CapturePCM/Mic/HiFi", ",4", 1);
		bad |= value(mgr, "=PlaybackPriority/Speaker/HiFi", "100", 0);
		/* Native profiles may intentionally provide their own hardware mixer. */
		if (stock) {
			bad |= snd_use_case_mgr_close(mgr) < 0;
			printf("stock guard_denied=%d\n", denied);
			return denied ? 4 : bad ? 1 : 0;
		}
		const char *mixer = NULL;
		rc = snd_use_case_get(mgr, "PlaybackMixerElem/Speaker/HiFi", &mixer);
		if (rc != -ENOENT) {
			fprintf(stderr, "Speaker PlaybackMixerElem must be absent (ENOENT), got %d\n", rc);
			bad = 1;
		} else {
			printf("PlaybackMixerElem/Speaker/HiFi=ENOENT\n");
		}
		free((void *)mixer);
		const char *cfg = NULL;
		rc = snd_use_case_get(mgr, "_alibcfg", &cfg);
		if ((rc < 0 && rc != -ENOENT) ||
		    (rc == 0 && strstr(cfg, "tas2783"))) {
			fprintf(stderr, "_alibcfg must not contain a TAS2783 remap (query result %d)\n", rc);
			bad = 1;
		} else {
			printf("_alibcfg legacy_tas_remap=absent\n");
		}
		free((void *)cfg);
		/* The actual parser must have imported the model master, not fallback. */
		char expected[160];
		snprintf(expected, sizeof(expected), "%s.conf", model);
		bad |= value(mgr, "_file", expected, 1);
		bad |= snd_use_case_mgr_close(mgr) < 0;
	}
	printf("guard_denied=%d optional_queries=%u forced_enoent=%u\n",
	       denied, optional_queries, missing_queries);
	if (optional_seen != 15 || (missing && missing_queries < 4)) {
		fprintf(stderr, "evaluation of all four optional speaker gates not observed\n");
		bad = 1;
	}
	return denied ? 4 : open_failed ? 3 : bad ? 1 : 0;
}
