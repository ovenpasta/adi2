pragma Ada_2022;

with Adi.SDL;
with Adi.SDL.Properties;
with Adi.SDL.Video;
with Interfaces.C;

--  In a test that withs this, Adi calls these in place of SDL's own, for
--  what the dummy driver has no way to show: a window that cannot be sized,
--  as on Android, and a screen keyboard.
package SDL_Stand_Ins is

   Size_Requests : Natural := 0;

   --  Fails, as Android's always does
   function Set_Window_Size
     (Win : Adi.SDL.Video.SDL_Window_Ptr; Width, Height : Interfaces.C.int)
      return Adi.SDL.C_bool
     with Export, Convention => C, External_Name => "SDL_SetWindowSize";

   Screen_Keyboard : Boolean := False;

   function Has_Screen_Keyboard return Adi.SDL.C_bool is
     (Adi.SDL.C_bool (Screen_Keyboard))
     with Export, Convention => C,
          External_Name => "SDL_HasScreenKeyboardSupport";

   --  Text input, whose type SDL has no way to ask for. All of it: in a
   --  static program, SDL's own SDL_StartTextInput would call this one.
   Text_Input_On   : Boolean := False;
   Text_Input_Type : Integer := -1;

   function Start_Text_Input
     (Win   : Adi.SDL.Video.SDL_Window_Ptr;
      Props : Adi.SDL.Properties.SDL_PropertiesID) return Adi.SDL.C_bool
     with Export, Convention => C,
          External_Name => "SDL_StartTextInputWithProperties";

   function Stop_Text_Input
     (Win : Adi.SDL.Video.SDL_Window_Ptr) return Adi.SDL.C_bool
     with Export, Convention => C, External_Name => "SDL_StopTextInput";

end SDL_Stand_Ins;
