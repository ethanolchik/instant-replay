#include "cpty.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <util.h>

extern char **environ;

pid_t cpty_spawn(char *const argv[], unsigned short rows, unsigned short cols, int *master) {
    struct winsize ws = {.ws_row = rows, .ws_col = cols};
    pid_t pid = forkpty(master, NULL, NULL, &ws);
    if (pid == 0) {
        signal(SIGPIPE, SIG_DFL);
        execvp(argv[0], argv);
        dprintf(2, "replay: %s: %s\n", argv[0], strerror(errno));
        _exit(errno == ENOENT ? 127 : 126);
    }
    if (pid > 0) fcntl(*master, F_SETFD, FD_CLOEXEC);
    return pid;
}

void cpty_resize(int master, unsigned short rows, unsigned short cols) {
    struct winsize ws = {.ws_row = rows, .ws_col = cols};
    ioctl(master, TIOCSWINSZ, &ws);
}

int cpty_spawn_with_pipes(const char *path, char *const argv[], pid_t *pid, int *write_fd, int *read_fd) {
    int in[2], out[2];
    if (pipe(in)) return errno;
    if (pipe(out)) { int e = errno; close(in[0]); close(in[1]); return e; }
    /* Move the child's ends clear of 3 and 4 so the dup2 calls cannot clobber each other. */
    int child_read = fcntl(in[0], F_DUPFD_CLOEXEC, 10);
    int child_write = fcntl(out[1], F_DUPFD_CLOEXEC, 10);
    close(in[0]);
    close(out[1]);
    fcntl(in[1], F_SETFD, FD_CLOEXEC);
    fcntl(out[0], F_SETFD, FD_CLOEXEC);
    fcntl(in[1], F_SETNOSIGPIPE, 1);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, child_read, 3);
    posix_spawn_file_actions_adddup2(&actions, child_write, 4);
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_CLOEXEC_DEFAULT);

    int err = posix_spawn(pid, path, &actions, &attr, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    close(child_read);
    close(child_write);
    if (err) { close(in[1]); close(out[0]); return err; }
    *write_fd = in[1];
    *read_fd = out[0];
    return 0;
}

int cpty_exit_code(int status) {
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}
