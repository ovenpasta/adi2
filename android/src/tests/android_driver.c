/* Has SDL's dummy video driver behave as its Android one, in what a program
   can see: Android_CreateDevice (SDL_androidvideo.c) sets no function to size,
   maximize, restore or place a window, none for popups and none to capture or
   warp the mouse, and there is a single window, as large as the screen.

   Set ANDROID_DRIVER to "phone" for all of it, or to "calls" for the failing
   functions alone, which leaves windows the size and number they are asked in.
   Nothing changes without it.

   In the static programs, the linker's --wrap (check.sh) has Adi call
   these.  For a native program, preload it:
     cc -shared -fPIC -DPRELOAD android_driver.c -o driver.so -ldl
     ANDROID_DRIVER=phone SDL_VIDEODRIVER=dummy LD_PRELOAD=./driver.so PROGRAM  */

#define _GNU_SOURCE
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct SDL_Window SDL_Window;
typedef struct SDL_Renderer SDL_Renderer;
typedef struct { int x, y, w, h; } SDL_Rect;
typedef void (*Dialog_Callback) (void *, const char *const *, int);

#define HIDDEN UINT64_C (0x8)	/* SDL_WINDOW_HIDDEN */

/* The surface that the activity leaves to SDL, the display, its density */
enum { SURFACE_W = 1080, SURFACE_H = 2170, DISPLAY_H = 2400 };
#define DENSITY 2.625f

extern bool SDL_SetError (const char *format, ...);
extern SDL_Renderer *SDL_CreateRenderer (SDL_Window *, const char *);
extern bool SDL_ShowWindow (SDL_Window *);

#ifdef PRELOAD
#include <dlfcn.h>
#define DEFINE(type, name, parameters) type name parameters
#define REAL(name) ((__typeof__ (&name)) dlsym (RTLD_NEXT, #name))
#else
#define DEFINE(type, name, parameters)		\
  extern type __real_##name parameters;		\
  type __wrap_##name parameters;		\
  type __wrap_##name parameters
#define REAL(name) __real_##name
#endif

static bool
mode_is (const char *wanted)
{
  const char *mode = getenv ("ANDROID_DRIVER");
  return mode && strcmp (mode, wanted) == 0;
}

static bool phone (void) { return mode_is ("phone"); }
static bool on (void) { return phone () || mode_is ("calls"); }

static bool
unsupported (const char *what)
{
  fprintf (stderr, "android driver: %s is not supported\n", what);
  return SDL_SetError ("That operation is not supported");
}

static SDL_Window *the_window;

DEFINE (SDL_Window *, SDL_CreateWindow,
	(const char *title, int w, int h, uint64_t flags))
{
  if (!phone ())
    return REAL (SDL_CreateWindow) (title, w, h, flags);
  if (the_window)
    {
      SDL_SetError ("Android only supports one window");
      return NULL;
    }
  the_window = REAL (SDL_CreateWindow) (title, SURFACE_W, SURFACE_H, flags);
  return the_window;
}

DEFINE (bool, SDL_CreateWindowAndRenderer,
	(const char *title, int w, int h, uint64_t flags, SDL_Window **window,
	 SDL_Renderer **renderer))
{
  if (!phone ())
    return REAL (SDL_CreateWindowAndRenderer) (title, w, h, flags, window,
					       renderer);
  if (the_window)
    return SDL_SetError ("Android only supports one window");
  *window = REAL (SDL_CreateWindow) (title, SURFACE_W, SURFACE_H,
				     flags | HIDDEN);
  *renderer = *window ? SDL_CreateRenderer (*window, NULL) : NULL;
  if (!*renderer)
    return false;
  the_window = *window;
  return flags & HIDDEN ? true : SDL_ShowWindow (*window);
}

DEFINE (void, SDL_DestroyWindow, (SDL_Window *window))
{
  if (window == the_window)
    the_window = NULL;
  REAL (SDL_DestroyWindow) (window);
}

DEFINE (SDL_Window *, SDL_CreatePopupWindow,
	(SDL_Window *parent, int x, int y, int w, int h, uint64_t flags))
{
  if (!on ())
    return REAL (SDL_CreatePopupWindow) (parent, x, y, w, h, flags);
  unsupported ("SDL_CreatePopupWindow");
  return NULL;
}

DEFINE (bool, SDL_SetWindowSize, (SDL_Window *window, int w, int h))
{
  return on () ? unsupported ("SDL_SetWindowSize")
	       : REAL (SDL_SetWindowSize) (window, w, h);
}

/* SDL notes the minimum, but fails to grow the window to it */
DEFINE (bool, SDL_SetWindowMinimumSize, (SDL_Window *window, int w, int h))
{
  return on () ? unsupported ("SDL_SetWindowMinimumSize")
	       : REAL (SDL_SetWindowMinimumSize) (window, w, h);
}

DEFINE (bool, SDL_MaximizeWindow, (SDL_Window *window))
{
  return on () ? unsupported ("SDL_MaximizeWindow")
	       : REAL (SDL_MaximizeWindow) (window);
}

DEFINE (bool, SDL_RestoreWindow, (SDL_Window *window))
{
  return on () ? unsupported ("SDL_RestoreWindow")
	       : REAL (SDL_RestoreWindow) (window);
}

DEFINE (float, SDL_GetWindowDisplayScale, (SDL_Window *window))
{
  return phone () ? DENSITY : REAL (SDL_GetWindowDisplayScale) (window);
}

DEFINE (bool, SDL_GetDisplayUsableBounds, (uint32_t display, SDL_Rect *bounds))
{
  if (!phone ())
    return REAL (SDL_GetDisplayUsableBounds) (display, bounds);
  *bounds = (SDL_Rect) { 0, 0, SURFACE_W, DISPLAY_H };
  return true;
}

DEFINE (bool, SDL_CaptureMouse, (bool enabled))
{
  return on () ? unsupported ("SDL_CaptureMouse")
	       : REAL (SDL_CaptureMouse) (enabled);
}

DEFINE (bool, SDL_WarpMouseGlobal, (float x, float y))
{
  return on () ? unsupported ("SDL_WarpMouseGlobal")
	       : REAL (SDL_WarpMouseGlobal) (x, y);
}

DEFINE (bool, SDL_HasScreenKeyboardSupport, (void))
{
  return phone () || REAL (SDL_HasScreenKeyboardSupport) ();
}

DEFINE (const char *, SDL_GetUserFolder, (int folder))
{
  if (!on ())
    return REAL (SDL_GetUserFolder) (folder);
  unsupported ("SDL_GetUserFolder");
  return NULL;
}

DEFINE (void, SDL_ShowOpenFolderDialog,
	(Dialog_Callback callback, void *data, SDL_Window *window,
	 const char *location, bool allow_many))
{
  if (!on ())
    {
      REAL (SDL_ShowOpenFolderDialog) (callback, data, window, location,
				       allow_many);
      return;
    }
  unsupported ("SDL_ShowOpenFolderDialog");
  callback (data, NULL, -1);
}
