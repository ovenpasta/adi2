pragma Ada_2022;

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

end SDL_Stand_Ins;
