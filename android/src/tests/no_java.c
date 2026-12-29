/* What the static tests need in place of Android and its Java side.
   The log: standard error.  */

#include <android/log.h>
#include <stdarg.h>
#include <stdio.h>

int
__android_log_write (int priority, const char *tag, const char *text)
{
  return fprintf (stderr, "[%d] %s: %s\n", priority, tag, text);
}

int
__android_log_vprint (int priority, const char *tag, const char *format,
		      va_list args)
{
  fprintf (stderr, "[%d] %s: ", priority, tag);
  vfprintf (stderr, format, args);
  return fprintf (stderr, "\n");
}

int
__android_log_print (int priority, const char *tag, const char *format, ...)
{
  va_list args;
  int count;

  va_start (args, format);
  count = __android_log_vprint (priority, tag, format, args);
  va_end (args);
  return count;
}

/* SDL without Java: relative paths are the current directory's, not those of
   the app's files directory, and there are no assets.  The linker's --wrap
   has SDL call these: check.sh lists them.  */

const char *
__wrap_SDL_GetAndroidInternalStoragePath (void)
{
  return ".";
}

_Bool
__wrap_Android_JNI_FileOpen (void **file, const char *name, const char *mode)
{
  (void) file;
  (void) name;
  (void) mode;
  return 0;
}

_Bool
__wrap_Android_JNI_GetAssetPathInfo (const char *path, void *info)
{
  (void) path;
  (void) info;
  return 0;
}

_Bool
__wrap_Android_JNI_EnumerateAssetDirectory (const char *path, void *callback,
					    void *data)
{
  (void) path;
  (void) callback;
  (void) data;
  return 0;
}

_Bool
__wrap_Android_JNI_GetLocale (char *locale, unsigned long size)
{
  (void) locale;
  (void) size;
  return 0;
}

/* Before it makes a renderer, SDL waits for the activity to be resumed */
_Bool
__wrap_Android_WaitActiveAndLockActivity (void)
{
  return 1;
}

/* What the activity tells SDL: nothing */
void
__wrap_Android_PumpEvents (long long timeout)
{
  (void) timeout;
}

extern void SDL_SetMainReady (void);

__attribute__ ((constructor)) static void
main_is_ready (void)
{
  SDL_SetMainReady ();
}
