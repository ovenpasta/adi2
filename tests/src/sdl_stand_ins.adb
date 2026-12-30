pragma Ada_2022;

with Interfaces.C.Strings;

package body SDL_Stand_Ins is

   function Set_Window_Size
     (Win : Adi.SDL.Video.SDL_Window_Ptr; Width, Height : Interfaces.C.int)
      return Adi.SDL.C_bool
   is
      pragma Unreferenced (Win, Width, Height);
   begin
      Size_Requests := Size_Requests + 1;
      return Adi.SDL.C_bool (False);
   end Set_Window_Size;

   function Start_Text_Input
     (Win   : Adi.SDL.Video.SDL_Window_Ptr;
      Props : Adi.SDL.Properties.SDL_PropertiesID) return Adi.SDL.C_bool
   is
      pragma Unreferenced (Win);
      use Adi.SDL.Properties;
      Key : Interfaces.C.Strings.chars_ptr :=
        Interfaces.C.Strings.New_String (Prop_Textinput_Type_Number);
   begin
      Text_Input_Type := Integer (SDL_GetNumberProperty (Props, Key, 0));
      Interfaces.C.Strings.Free (Key);
      Text_Input_On := True;
      return Adi.SDL.C_bool (True);
   end Start_Text_Input;

   function Stop_Text_Input
     (Win : Adi.SDL.Video.SDL_Window_Ptr) return Adi.SDL.C_bool
   is
      pragma Unreferenced (Win);
   begin
      Text_Input_On := False;
      return Adi.SDL.C_bool (True);
   end Stop_Text_Input;

end SDL_Stand_Ins;
