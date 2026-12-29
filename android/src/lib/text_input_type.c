/* SDL gives the keyboard its type when it shows it, and does nothing with a
   new one while it is up, as it is when the user goes from a text field to
   one for a password.  AdiActivity then sets it.  The linker's --wrap
   (adi_app.gpr) has Adi call this.  */

#include <stdbool.h>
#include <stdint.h>

/* As in AdiActivity.java */
#define COMMAND_TEXT_INPUT_TYPE 0x8000

extern bool __real_SDL_StartTextInputWithProperties (void *window,
						     uint32_t props);
extern int64_t SDL_GetNumberProperty (uint32_t props, const char *name,
				      int64_t default_value);
extern bool SDL_SendAndroidMessage (uint32_t command, int param);

bool
__wrap_SDL_StartTextInputWithProperties (void *window, uint32_t props)
{
  static int last;  /* SDL_TEXTINPUT_TYPE_TEXT, SDL's default */
  int type = (int) SDL_GetNumberProperty (props, "SDL.textinput.type", 0);
  bool started = __real_SDL_StartTextInputWithProperties (window, props);

  if (started && type != last && SDL_SendAndroidMessage
				   (COMMAND_TEXT_INPUT_TYPE, type))
    last = type;
  return started;
}
