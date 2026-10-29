#include "PlocProcessSupport.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <util.h>

static int high_fd(int fd) {
    int copy = fcntl(fd, F_DUPFD_CLOEXEC, 10);
    int saved = errno;
    close(fd);
    errno = saved;
    return copy;
}

static int make_pipe(int fds[2]) {
    int original[2];
    if (pipe(original)) return errno;
    fds[0] = high_fd(original[0]);
    fds[1] = high_fd(original[1]);
    return (fds[0] < 0 || fds[1] < 0) ? errno : 0;
}

static int spawn_process(const char *launcher, const char *executable, const char *directory,
               int pty, int gate_timeout_ms, const ploc_registration_manifest *manifest,
               char *const arguments[], char *const environment[], ploc_process *result) {
    *result = (ploc_process){ .pid = -1, .input_fd = -1, .output_fd = -1,
        .error_fd = -1, .ready_fd = -1, .gate_fd = -1 };
    int ready[2] = {-1,-1}, gate[2] = {-1,-1}, in[2] = {-1,-1};
    int registration[2] = {-1,-1};
    int out[2] = {-1,-1}, err[2] = {-1,-1}, master = -1, slave = -1;
    int code = 0, actions_ready = 0, attr_ready = 0;
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    char **argv = NULL;
    if ((code = make_pipe(ready)) || (code = make_pipe(gate))) goto cleanup;
    if (manifest) {
        if (sizeof(*manifest) > PLOC_REGISTRATION_MAX || (code = make_pipe(registration))) { if (!code) code = EINVAL; goto cleanup; }
        size_t offset = 0;
        while (offset < sizeof(*manifest)) {
            ssize_t count = write(registration[1], (const char *)manifest + offset, sizeof(*manifest) - offset);
            if (count < 0 && errno == EINTR) continue;
            if (count <= 0) { code = count < 0 ? errno : EIO; goto cleanup; }
            offset += (size_t)count;
        }
        close(registration[1]); registration[1] = -1;
    }
    if (pty) {
        if (openpty(&master, &slave, NULL, NULL, NULL)) { code = errno; goto cleanup; }
        master = high_fd(master); slave = high_fd(slave);
        if (master < 0 || slave < 0) { code = errno; goto cleanup; }
        in[1] = fcntl(master, F_DUPFD_CLOEXEC, 10);
        if (in[1] < 0) { code = errno; goto cleanup; }
    } else if ((code = make_pipe(in)) || (code = make_pipe(out)) || (code = make_pipe(err))) goto cleanup;
    if ((code = posix_spawn_file_actions_init(&actions))) goto cleanup;
    actions_ready = 1;
    if ((code = posix_spawnattr_init(&attr))) goto cleanup;
    attr_ready = 1;
    // Only explicit dup2 targets survive exec; unrelated descriptors never reach the launcher.
    if ((code = posix_spawnattr_setflags(&attr, POSIX_SPAWN_CLOEXEC_DEFAULT))) goto cleanup;
#define DUP(source, target) if ((code = posix_spawn_file_actions_adddup2(&actions, source, target))) goto cleanup
    DUP(pty ? slave : in[0], STDIN_FILENO);
    DUP(pty ? slave : out[1], STDOUT_FILENO);
    DUP(pty ? slave : err[1], STDERR_FILENO);
    DUP(ready[1], PLOC_READY_FD);
    DUP(gate[0], PLOC_GATE_FD);
    if (manifest) { DUP(registration[0], PLOC_REGISTRATION_FD); }
#undef DUP
    char parent[32], timeout[32];
    snprintf(parent, sizeof(parent), "%d", getpid());
    snprintf(timeout, sizeof(timeout), "%d", gate_timeout_ms);
    size_t count = 0;
    while (arguments && arguments[count]) count++;
    argv = calloc(count + 8, sizeof(char *));
    if (!argv) { code = ENOMEM; goto cleanup; }
    argv[0] = (char *)launcher; argv[1] = manifest ? "--stdio-registered" : pty ? "--pty" : "--stdio";
    argv[2] = parent; argv[3] = timeout; argv[4] = (char *)directory;
    argv[5] = (char *)executable;
    for (size_t i = 0; i < count; i++) argv[6+i] = arguments[i];
    pid_t pid;
    code = posix_spawn(&pid, launcher, &actions, &attr, argv, environment);
    if (code) goto cleanup;
    result->pid = pid;
    result->input_fd = in[1]; in[1] = -1;
    result->output_fd = pty ? master : out[0];
    if (pty) master = -1; else out[0] = -1;
    result->error_fd = err[0]; err[0] = -1;
    result->ready_fd = ready[0]; ready[0] = -1;
    result->gate_fd = gate[1]; gate[1] = -1;
    // Per-descriptor suppression; never change the host's process-wide signal disposition.
    fcntl(result->gate_fd, F_SETNOSIGPIPE, 1);
    fcntl(result->input_fd, F_SETNOSIGPIPE, 1);
cleanup:
    free(argv);
    if (attr_ready) posix_spawnattr_destroy(&attr);
    if (actions_ready) posix_spawn_file_actions_destroy(&actions);
    int fds[] = {ready[0],ready[1],gate[0],gate[1],in[0],in[1],out[0],out[1],err[0],err[1],master,slave,registration[0],registration[1]};
    for (size_t i = 0; i < sizeof(fds)/sizeof(fds[0]); i++) if (fds[i] >= 0) close(fds[i]);
    return code;
}

int ploc_spawn(const char *launcher, const char *executable, const char *directory,
               int pty, int gate_timeout_ms, char *const arguments[], char *const environment[], ploc_process *result) {
    return spawn_process(launcher, executable, directory, pty, gate_timeout_ms, NULL, arguments, environment, result);
}
int ploc_spawn_registered(const char *launcher, const char *executable, const char *directory,
               int gate_timeout_ms, const ploc_registration_manifest *manifest,
               char *const arguments[], char *const environment[], ploc_process *result) {
    if (!manifest) return EINVAL;
    return spawn_process(launcher, executable, directory, 0, gate_timeout_ms, manifest, arguments, environment, result);
}

int ploc_exit_code(int status) {
    return WIFEXITED(status) ? WEXITSTATUS(status) : (WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1);
}
