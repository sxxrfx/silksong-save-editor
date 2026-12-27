// Several copies of the editor are tested at once, and the user may be playing. Each copy sees only the game that was started in its own home.
#include <libproc.h>
#include <stdlib.h>
#include <string.h>

static int path(int pid, void *buffer, uint32_t size) {
    int length = proc_pidpath(pid, buffer, size);
    const char *home = getenv("STANDIN");
    return length > 0 && strstr(buffer, "Hollow Knight Silksong") && !(home && !strncmp(buffer, home, strlen(home))) ? 0 : length;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *new, *old; } swap = {path, proc_pidpath};
