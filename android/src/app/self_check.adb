--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Exceptions;
with Ada.Text_IO;
with Adi.App;
with Adi.Core;
with Adi.CSS_Styles; use Adi.CSS_Styles;
with Adi.Dispatch;
with Adi.OS;
with Adi.Widget;
with Adi.Widget.Label;
with Adi.Window;

--  What only an app's process can show: exceptions, signals and tasks next
--  to Java's runtime, the unpacked assets, and a window that draws. Writes
--  PASS and FAIL lines, and DONE at the end, to the log: run.sh reads them.
procedure Self_Check is

   Passed, Failed : Natural := 0;

   procedure Check (What : String; OK : Boolean) is
   begin
      Ada.Text_IO.Put_Line ((if OK then "PASS: " else "FAIL: ") & What);
      if OK then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
      end if;
   end Check;

   type Integer_Access is access all Integer;
   Nowhere : Integer_Access := null with Volatile;

   --  Only a caller is sure to handle an exception that a signal raises
   function Get (From : Integer_Access) return Integer is (From.all)
     with No_Inline;

   function Depth (N : Natural) return Natural with No_Inline;
   function Depth (N : Natural) return Natural is
      Room : array (1 .. 256) of Natural := [others => N] with Volatile;
   begin
      return (if N = Natural'Last then 0 else Depth (N + 1) + Room (1 + N mod 256));
   end Depth;

   procedure Check_Exceptions is
      Ignored : Integer with Volatile;
   begin
      begin
         raise Program_Error with "on purpose";
      exception
         when E : Program_Error =>
            Check ("raise", Ada.Exceptions.Exception_Message (E) = "on purpose");
      end;
      begin
         Ignored := Get (Nowhere);
         Check ("null access", False);
      exception
         when Constraint_Error => Check ("null access", True);
      end;
      for Try in 1 .. 2 loop
         begin
            Ignored := Depth (0);
            Check ("stack overflow" & Try'Image, False);
         exception
            when Storage_Error => Check ("stack overflow" & Try'Image, True);
         end;
      end loop;
   end Check_Exceptions;

   procedure Check_Tasks is
      Handled : Boolean := False with Atomic;
      task type Worker;
      task body Worker is
      begin
         raise Constraint_Error;
      exception
         when Constraint_Error => Handled := True;
      end Worker;
   begin
      declare
         W : Worker;
         pragma Unreferenced (W);
      begin
         null;
      end;
      Check ("a task, and an exception in it", Handled);
   end Check_Tasks;

   A : Adi.App.App;
   W : Adi.Window.Window_Handle;

   --  Before the window goes with the loop
   procedure Look_And_Quit is
      use type Adi.Core.Pixel_Type;
      Size : constant Adi.Core.Size_2D := Adi.Window.Actual_Size (W);
   begin
      Check ("window size" & Size.Width'Image & " x" & Size.Height'Image,
             Size.Width > 0.0 and then Size.Height > 0.0);
      Check ("frames drawn", Adi.Window.Get_Frame_Stats (W).Frame_No > 0);
      Adi.App.Request_Quit;
   end Look_And_Quit;

   procedure Check_Window is
      task Later;
      task body Later is
      begin
         delay 2.0;
         Adi.Dispatch.Post (Look_And_Quit'Unrestricted_Access);
      end Later;
   begin
      A.Init;
      W := Adi.Window.Create_Window_Handle
        ("Self check", Adi.Window.Extent (Px (320.0), Px (240.0)));
      Adi.Window.Set_Root
        (W, Adi.Widget.Label."+" (Adi.Widget.Label.Create_Handle ("Self check")));
      A.Add_Window (W);
      A.Run;
      Check ("the loop ended", True);
   end Check_Window;

begin
   Check_Exceptions;
   Check_Tasks;
   Check ("assets", Ada.Directories.Exists ("assets/icons.svg"));
   Check ("temporary directory", Ada.Directories.Exists (Adi.OS.Temp_Directory));
   Check_Window;
   Ada.Text_IO.Put_Line
     ("DONE:" & Passed'Image & " passed," & Failed'Image & " failed");
end Self_Check;
