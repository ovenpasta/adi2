with Interfaces.C;
with System;

package body Adi.Build_Target is

   use Interfaces.C;

   function Get_Module_Handle (Name : char_array) return System.Address
     with Import, Convention => Stdcall, External_Name => "GetModuleHandleA";

   --  Looked up: 32-bit Windows XP has none, and a program that links to
   --  it would not start there.
   type Stack_Guarantee is access function
     (Bytes : in out unsigned_long) return int
     with Convention => Stdcall;

   function Get_Proc_Address
     (Module : System.Address; Name : char_array) return Stack_Guarantee
     with Import, Convention => Stdcall, External_Name => "GetProcAddress";

   Set_Thread_Stack_Guarantee : constant Stack_Guarantee :=
     Get_Proc_Address
       (Get_Module_Handle (To_C ("kernel32.dll")), To_C ("SetThreadStackGuarantee"));

   procedure Reserve_Handler_Stack is
      Bytes   : unsigned_long := Handler_Stack_Bytes;
      Ignored : int;
   begin
      if Set_Thread_Stack_Guarantee /= null then
         Ignored := Set_Thread_Stack_Guarantee (Bytes);
      end if;
   end Reserve_Handler_Stack;

end Adi.Build_Target;
