/* statx for Android 10, whose C library lacks it (it came with API level
   30): what config/posix/adi-os-modes.adb reads of it.  Weak, as the static C
   library, which only the tests link, has it at every level.  */

#define _GNU_SOURCE
#include <string.h>
#include <sys/stat.h>

#if __ANDROID_API__ < 30
__attribute__ ((weak)) int
statx (int dir, const char *path, int flags, unsigned int mask,
       struct statx *to)
{
  struct stat from;

  (void) mask;
  if (fstatat (dir, path, &from, flags) != 0)
    return -1;
  memset (to, 0, sizeof *to);
  to->stx_mask = STATX_TYPE | STATX_MODE | STATX_UID;
  to->stx_mode = from.st_mode;
  to->stx_uid = from.st_uid;
  return 0;
}
#else
typedef int not_empty;
#endif
