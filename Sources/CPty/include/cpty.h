#ifndef CPTY_H
#define CPTY_H
#include <sys/types.h>

/// Runs argv in a new pseudo-terminal. Returns the child pid, or -1. The master fd goes in *master.
pid_t cpty_spawn(char *const argv[], unsigned short rows, unsigned short cols, int *master);
void cpty_resize(int master, unsigned short rows, unsigned short cols);

/// Spawns path with a pipe pair on fds 3 (child reads) and 4 (child writes).
/// No other descriptors are inherited apart from /dev/null on stdio. Returns 0 or an errno value.
int cpty_spawn_with_pipes(const char *path, char *const argv[], pid_t *pid, int *write_fd, int *read_fd);

int cpty_exit_code(int status);
#endif
