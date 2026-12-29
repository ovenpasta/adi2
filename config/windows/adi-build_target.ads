with Adi.Render_Drivers; use Adi.Render_Drivers;

package Adi.Build_Target is
   type Platform_Kind is (Linux, macOS, Windows);
   Platform : constant Platform_Kind := Windows;

   --  The renderers SDL builds for this platform. Naming another is a
   --  compile-time warning, and an Assertion_Error with assertions on.
   subtype Render_Driver is Render_Driver_Kind
     with Static_Predicate =>
       Render_Driver in Direct3D | Direct3D11 | Direct3D12
                     | OpenGL | OpenGLES2 | Vulkan | GPU | Software;

   --  Stack Windows holds back from the calling thread for handling its
   --  overflow. Raising in the handler stores the processor's registers
   --  twice, 11 KiB each time with AMX, where Windows leaves about 28.
   Handler_Stack_Bytes : constant := 32 * 1_024;

   --  Holds them back, from the first call in a thread on. A stack too
   --  small for it, and 32-bit Windows XP, stay as they are.
   procedure Reserve_Handler_Stack;
end Adi.Build_Target;
