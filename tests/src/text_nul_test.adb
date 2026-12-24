pragma Ada_2022;

with Ada.Calendar;
with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;          use Ada.Text_IO;
with Adi.Core;             use Adi.Core;
with Adi.C_Text_Testing;
with Adi.CSS_Styles;       use Adi.CSS_Styles;
with Adi.Font;
with Adi.Image;
with Adi.OS;
with Adi.Render;
with Adi.SDL;              use Adi.SDL;
with Adi.SDL.Events;       use Adi.SDL.Events;
with Adi.SDL.PixelFormat;  use Adi.SDL.PixelFormat;
with Adi.SDL.Render;       use Adi.SDL.Render;
with Adi.SDL.Surface;      use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.Text_Buffer;
with Adi.Widget;           use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Label;
with Adi.Widget.Html_View;
with Adi.Widget.Text_Editor;
with Adi.Widget.Text_Input;
with Adi.Widget_Styles;     use Adi.Widget_Styles;
with Interfaces;
with Interfaces.C;         use Interfaces.C;
with Test_Support;         use Test_Support;

--  A NUL in a widget's text: the text ends at its first NUL. Every
--  measure of a text is its shown prefix's, the same each time; a label
--  or an input draws the prefix's pixels; carets and selections stop
--  where what shows stops, over the bytes stored, which edits keep.

procedure Text_Nul_Test is

   NUL : constant Character := ASCII.NUL;
   LF  : constant Character := ASCII.LF;

   function B (Code : Natural) return Character is (Character'Val (Code));

   type Handles is array (Positive range <>) of Widget_Handle;
   type Naturals is array (Positive range <>) of Natural;
   type Scancodes is array (Positive range <>) of SDL_Scancode;

   package Text_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   --  Measures asked of one text, each compared with the first.
   Repeats : constant := 50;

   Canvas_W : constant := 200;
   Canvas_H : constant := 48;

   Canvas   : SDL_Surface_Ptr;
   Renderer : SDL_Renderer_Ptr;
   --  One context for every draw, so an item drawn again keeps its text
   --  object and is given its new text.
   Ctx      : Adi.Render.Render_Context;
   Attrs    : Adi.Font.Font_Attributes;

   function Shown (S : String) return String is
   begin
      for I in S'Range loop
         if S (I) = NUL then
            return S (S'First .. I - 1);
         end if;
      end loop;
      return S;
   end Shown;

   --  S with its bytes past ASCII printable as \NNN, for messages.
   function Image (S : String) return String is
      R : String (1 .. 4 * S'Length + 2);
      N : Natural := 1;
   begin
      R (1) := '"';
      for C of S loop
         if Character'Pos (C) in 32 .. 126 then
            N := N + 1;
            R (N) := C;
         else
            declare
               V : constant Natural := Character'Pos (C);
            begin
               R (N + 1 .. N + 4) :=
                 ['\', B (48 + V / 64), B (48 + V / 8 mod 8), B (48 + V mod 8)];
               N := N + 4;
            end;
         end if;
      end loop;
      N := N + 1;
      R (N) := '"';
      return R (1 .. N);
   end Image;

   function Same (L, R : Size_2D) return Boolean is
     (L.Width = R.Width and then L.Height = R.Height);

   function Image (S : Size_2D) return String is
     (S.Width'Image & " x" & S.Height'Image);

   ---------------------------------------------------------------------------
   --  Adi.Font: each measure of a text is that of the text to its NUL.
   ---------------------------------------------------------------------------

   procedure Check_Measures (Text : String) is
      Prefix : constant String := Shown (Text);
      What   : constant String := Image (Text);
      First  : constant Size_2D := Adi.Font.Measure_Text (Attrs, Text);
      Steady : Boolean := True;
   begin
      for K in 1 .. Repeats loop
         Steady := Steady and then Same (Adi.Font.Measure_Text (Attrs, Text), First);
         Steady := Steady
           and then Same (Adi.Font.Measure_Text (Attrs, Text, RTL => True),
                          Adi.Font.Measure_Text (Attrs, Text, RTL => True));
      end loop;
      Assert (Steady, What & " measures the same every time");
      Assert (Same (First, Adi.Font.Measure_Text (Attrs, Prefix)),
              What & " measures as " & Image (Prefix) & ":" & Image (First)
              & " against" & Image (Adi.Font.Measure_Text (Attrs, Prefix)));
      Assert (Same (Adi.Font.Measure_Text (Attrs, Text, RTL => False),
                    Adi.Font.Measure_Text (Attrs, Prefix, RTL => False))
              and then Same (Adi.Font.Measure_Text (Attrs, Text, RTL => True),
                             Adi.Font.Measure_Text (Attrs, Prefix, RTL => True)),
              What & " shaped either way measures as " & Image (Prefix));
      Assert (Same (Adi.Font.Measure_Text_Wrapped (Attrs, Text, 30.0),
                    Adi.Font.Measure_Text_Wrapped (Attrs, Prefix, 30.0)),
              What & " wrapped measures as " & Image (Prefix));
      Assert (Adi.Font.Measure_Min_Text_Width (Attrs, Text)
                = Adi.Font.Measure_Min_Text_Width (Attrs, Prefix),
              What & " has the narrowest width of " & Image (Prefix));
      if Prefix'Length = 0 then
         Assert (Same (First, (0.0, 0.0)), What & " measures as the empty text, 0 x 0");
      end if;
   end Check_Measures;

   --  Text measured, bytes no font sequence reads included: the same
   --  each time.
   procedure Check_Steady (Text : String) is
      First  : constant Size_2D := Adi.Font.Measure_Text (Attrs, Text);
      Steady : Boolean := True;
   begin
      for K in 1 .. Repeats loop
         Steady := Steady and then Same (Adi.Font.Measure_Text (Attrs, Text), First);
      end loop;
      Assert (Steady, Image (Text) & " measures the same every time");
   end Check_Steady;

   procedure Test_Measures is
      N_M : constant String := "n" & NUL & "m x";
   begin
      Section ("Adi.Font measures a text to its first NUL");
      Check_Measures (N_M);
      Check_Measures (NUL & "abc");
      Check_Measures ("abc" & NUL);
      Check_Measures (NUL & NUL & NUL);
      Check_Measures ("");
      --  U+00E9 cut by a NUL after its lead byte, and bytes UTF-8 reads
      --  as no character.
      Check_Measures (B (16#C3#) & NUL & B (16#A9#) & "z");
      Check_Measures (B (16#FF#) & "a" & NUL & "b");
      Check_Measures ("a" & NUL & " longword");
      Check_Steady ([1 => B (16#C3#)]);
      Check_Steady ("x" & B (16#E2#) & B (16#82#));
      Check_Steady (B (16#80#) & B (16#BF#) & B (16#FE#));

      Assert (Adi.Font.Measure_Text (Attrs, N_M).Width > 0.0
              and then Adi.Font.Measure_Text (Attrs, N_M).Width
                       < Adi.Font.Measure_Text (Attrs, "nm x").Width,
              "the text after the NUL adds no width");
      Assert (Adi.Font.Measure_Min_Text_Width (Attrs, "a" & NUL & " longword")
                < Adi.Font.Measure_Min_Text_Width (Attrs, "longword"),
              "nor do its words widen the narrowest width");
   end Test_Measures;

   ---------------------------------------------------------------------------
   --  Drawing: the pixels of the text to its NUL.
   ---------------------------------------------------------------------------

   type Drawing is record
      Sum       : Interfaces.Unsigned_64 := 0;
      Ink_Left  : Integer := Integer'Last;
      Ink_Right : Integer := -1;
   end record;

   function Draw (H : Widget_Handle) return Drawing is
      use type Interfaces.Unsigned_64;
      Unused : Adi.SDL.C_bool;
      D      : Drawing;
      R, G, Bl, A : aliased Uint8;
   begin
      Unused := SDL_SetRenderDrawColor (Renderer, 128, 128, 128, 255);
      Unused := SDL_RenderClear (Renderer);
      Unused := SDL_SetRenderDrawBlendMode (Renderer, SDL_BLENDMODE_BLEND);
      Set_Geometry (H, (X => 10.0, Y => 4.0, Width => 180.0, Height => 40.0));
      Layout_Tree (H);
      Update (H);
      Render_Tree (H, Ctx);
      Unused := SDL_RenderPresent (Renderer);
      for Y in 0 .. Canvas_H - 1 loop
         for X in 0 .. Canvas_W - 1 loop
            if Boolean (SDL_ReadSurfacePixel
                          (Canvas, int (X), int (Y), R'Access, G'Access, Bl'Access, A'Access))
            then
               D.Sum := D.Sum * 31
                 + Interfaces.Unsigned_64 (R) * 65536
                 + Interfaces.Unsigned_64 (G) * 256 + Interfaces.Unsigned_64 (Bl);
               if Natural (R) /= 128 or else Natural (G) /= 128 or else Natural (Bl) /= 128 then
                  D.Ink_Left := Integer'Min (D.Ink_Left, X);
                  D.Ink_Right := Integer'Max (D.Ink_Right, X);
               end if;
            end if;
         end loop;
      end loop;
      return D;
   end Draw;

   function Label_Of (Text : String) return Widget_Handle is
     (Adi.Widget.Label.To_Widget_Handle (Adi.Widget.Label.Create_Handle (Text)));

   procedure Check_Label (Text : String) is
      use type Interfaces.Unsigned_64;
      With_Nul : Widget_Handle := Label_Of (Text);
      Prefix   : Widget_Handle := Label_Of (Shown (Text));
      Drawn    : constant Drawing := Draw (With_Nul);
      Expected : constant Drawing := Draw (Prefix);
      Again    : constant Drawing := Draw (With_Nul);
      Width    : constant Pixel_Type := Adi.Font.Measure_Text (Attrs, Text).Width;
   begin
      Assert (Drawn.Sum = Expected.Sum and then Again.Sum = Drawn.Sum,
              "a label of " & Image (Text) & " draws the pixels of "
              & Image (Shown (Text)) & ", every time");
      Assert (Same (Get_Preferred_Size (With_Nul), Get_Preferred_Size (Prefix)),
              "and asks the size of one:" & Image (Get_Preferred_Size (With_Nul)));
      if Shown (Text)'Length = 0 then
         Assert (Drawn.Ink_Right < 0, "and draws nothing");
      else
         --  Ink inside the text's measured box, glyph side bearings aside.
         Assert (Drawn.Ink_Right >= Drawn.Ink_Left
                 and then Drawn.Ink_Right - Drawn.Ink_Left + 1 <= Integer (Width) + 2,
                 "and inks no wider than it measures:" & Drawn.Ink_Left'Image & " .."
                 & Drawn.Ink_Right'Image & " in" & Width'Image);
      end if;
      Destroy (With_Nul);
      Destroy (Prefix);
   end Check_Label;

   procedure Test_Labels is
   begin
      Section ("a label draws and sizes the text to its first NUL");
      Check_Label ("n" & NUL & "m x");
      Check_Label (NUL & "abc");
      Check_Label ("abc" & NUL);
      Check_Label (NUL & NUL & NUL);
      Check_Label (B (16#C3#) & NUL & B (16#A9#) & "z");
      declare
         Whole : Widget_Handle := Label_Of ("nm x");
         Cut   : Widget_Handle := Label_Of ("n" & NUL & "m x");
      begin
         Assert (Draw (Whole).Ink_Right > Draw (Cut).Ink_Right,
                 "the text after the NUL is not drawn");
         Destroy (Whole);
         Destroy (Cut);
      end;

      --  A label already drawn, its text changed: the text object it
      --  holds is given the new text.
      declare
         use type Interfaces.Unsigned_64;
         L     : constant Adi.Widget.Label.Label_Handle := Adi.Widget.Label.Create_Handle ("abc");
         H     : Widget_Handle := Adi.Widget.Label.To_Widget_Handle (L);
         Ab    : Widget_Handle := Label_Of ("ab");
         Abc   : Widget_Handle := Label_Of ("abc");
         First : constant Drawing := Draw (H);
      begin
         Assert (First.Sum = Draw (Abc).Sum, "a label of ""abc"" draws as one");
         Adi.Widget.Label.Set_Text (L, "ab" & NUL & "cd");
         Assert (Draw (H).Sum = Draw (Ab).Sum
                 and then Same (Get_Preferred_Size (H), Get_Preferred_Size (Ab)),
                 "given ""ab"" NUL ""cd"" once drawn, it draws and sizes as ""ab""");
         Adi.Widget.Label.Set_Text (L, "abc");
         Assert (Draw (H).Sum = First.Sum
                 and then Same (Get_Preferred_Size (H), Get_Preferred_Size (Abc)),
                 "and given ""abc"" again, as ""abc""");
         Adi.Widget.Label.Set_Text (L, NUL & "abc");
         Assert (Draw (H).Ink_Right < 0, "given a text starting with a NUL, nothing");
         Destroy (H);
         Destroy (Ab);
         Destroy (Abc);
      end;
   end Test_Labels;


   ---------------------------------------------------------------------------
   --  Text input: what shows is the text to its NUL; edits keep the bytes.
   ---------------------------------------------------------------------------

   function Only_Item_X (H : Widget_Handle; P : Part_Kind) return Pixel_Type is
   begin
      Build_Items (H);
      return Get_Items_For_Part (H, P).First_Element.Geometry.X;
   end Only_Item_X;

   function Only_Item (H : Widget_Handle; P : Part_Kind) return Item is
   begin
      Build_Items (H);
      return Get_Items_For_Part (H, P).First_Element;
   end Only_Item;

   procedure Key (H : Widget_Handle; Code : SDL_Scancode; Mods : SDL_Keymod := 0) is
   begin
      On_Key_Down (H, Code, Mods, False);
   end Key;

   procedure Test_Text_Input is
      use Adi.Widget.Text_Input;
      Stored : constant String := "ab" & NUL & "cd";
      W      : constant Text_Input_Handle := Create_Handle (Stored);
      H      : constant Widget_Handle := +W;
      Plain  : constant Text_Input_Handle := Create_Handle ("ab");
      X      : array (0 .. 5) of Pixel_Type;
      Steady : Boolean := True;

      procedure Place (Column : Natural; Extend : Boolean := False) is
      begin
         if not Extend then
            Key (H, SDL_SCANCODE_HOME);
         end if;
         for K in 1 .. Column loop
            Key (H, SDL_SCANCODE_RIGHT, (if Extend then SDL_KMOD_SHIFT else 0));
         end loop;
      end Place;
   begin
      Section ("a text input over a NUL");
      for Each of Handles'[H, +Plain] loop
         Set_Geometry (Each, (X => 0.0, Y => 0.0, Width => 300.0, Height => 40.0));
         Set_State (Each, State_Focused, True);
      end loop;

      Key (H, SDL_SCANCODE_HOME);
      for C in 0 .. 5 loop
         X (C) := Only_Item_X (H, Cursor_Part);
         for K in 1 .. 3 loop
            Steady := Steady and then Only_Item_X (H, Cursor_Part) = X (C);
         end loop;
         if C < 5 then
            Key (H, SDL_SCANCODE_RIGHT);
         end if;
      end loop;
      Assert (Steady, "the caret sits at the same place every build");
      Assert (X (0) < X (1) and then X (1) < X (2),
              "the caret moves over what shows:" & X (0)'Image & X (1)'Image & X (2)'Image);
      Assert (X (3) = X (2) and then X (4) = X (2) and then X (5) = X (2),
              "and stays where it ends, over the NUL and the bytes past it:"
              & X (3)'Image & X (4)'Image & X (5)'Image);
      Key (+Plain, SDL_SCANCODE_END);
      Assert (Only_Item_X (+Plain, Cursor_Part) = X (2),
              "which is where it ends for the text to the NUL");
      Assert (Only_Item (H, Text_Part).Geometry.Height
                = Only_Item (+Plain, Text_Part).Geometry.Height,
              "the text's line is as tall as that text's");

      Place (3);
      On_Text_Input (H, "Z");
      Assert (Get_Text (W) = "ab" & NUL & "Zcd", "typing past the NUL inserts there");
      Key (H, SDL_SCANCODE_BACKSPACE);
      Assert (Get_Text (W) = Stored, "and backspace takes it out");
      Place (2);
      Key (H, SDL_SCANCODE_DELETE);
      Assert (Get_Text (W) = "abcd", "delete before the NUL removes it");
      Key (H, SDL_SCANCODE_END);
      Assert (Only_Item_X (H, Cursor_Part) > X (2), "and what followed it shows");
      Set_Text (W, Stored);

      Place (1);
      Place (4, Extend => True);
      declare
         Sel : constant Item := Only_Item (H, Selected_Part);
      begin
         Assert (Sel.Geometry.X = X (1) and then Sel.Geometry.Width = X (2) - X (1),
                 "a selection over the NUL highlights what shows of it:"
                 & Sel.Geometry.X'Image & Sel.Geometry.Width'Image);
      end;
      Key (H, SDL_SCANCODE_C, SDL_KMOD_CTRL);
      Assert (Adi.OS.Get_Clipboard_Text = "b",
              "copied, the clipboard holds what shows of it: "
              & Image (Adi.OS.Get_Clipboard_Text));
      Key (H, SDL_SCANCODE_X, SDL_KMOD_CTRL);
      Assert (Get_Text (W) = "a", "cut takes the whole selection out");
      Key (H, SDL_SCANCODE_V, SDL_KMOD_CTRL);
      Assert (Get_Text (W) = "ab", "and paste puts back what the clipboard holds");

      Set_Text (W, Stored);
      On_Mouse_Down (H, 290.0, 20.0, Left_Button, 1);
      On_Mouse_Up (H, 290.0, 20.0, Left_Button);
      On_Text_Input (H, "Q");
      Assert (Get_Text (W) = "abQ" & NUL & "cd",
              "a click past the end puts the caret where what shows ends: "
              & Image (Get_Text (W)));

      Set_Text (W, NUL & "cd");
      Key (H, SDL_SCANCODE_END);
      Assert (Only_Item_X (H, Cursor_Part) = X (0),
              "with nothing shown the caret stays at the start");
      Set_Text (Plain, "");
      Assert (Only_Item (H, Cursor_Part).Geometry.Height
                = Only_Item (+Plain, Cursor_Part).Geometry.Height,
              "as tall as in an empty input");

      Set_Text (W, Stored);
      Set_Password_Mode (W, True);
      Set_Text (Plain, "ab");
      Set_Password_Mode (Plain, True);
      Key (H, SDL_SCANCODE_END);
      Key (+Plain, SDL_SCANCODE_END);
      Assert (Only_Item_X (H, Cursor_Part) = Only_Item_X (+Plain, Cursor_Part)
              and then Length (Only_Item (H, Text_Part).Text_Content)
                       = Length (Only_Item (+Plain, Text_Part).Text_Content),
              "masked, the mask covers what shows: the caret ends where it does for ab");
      Key (H, SDL_SCANCODE_HOME);
      Key (H, SDL_SCANCODE_RIGHT);
      Key (+Plain, SDL_SCANCODE_HOME);
      Key (+Plain, SDL_SCANCODE_RIGHT);
      Assert (Only_Item_X (H, Cursor_Part) = Only_Item_X (+Plain, Cursor_Part),
              "and a column before the NUL masks as there");
      On_Mouse_Down (H, 290.0, 20.0, Left_Button, 1);
      On_Mouse_Up (H, 290.0, 20.0, Left_Button);
      On_Text_Input (H, "Q");
      Assert (Get_Text (W) = "abQ" & NUL & "cd",
              "a click past the masked end puts the caret before the NUL");
      Set_Password_Mode (W, False);
      Set_Password_Mode (Plain, False);
   end Test_Text_Input;

   --  A masked input over malformed UTF-8 is one of as many letters as
   --  the text has caret stops: mask, caret, selection, clicks, edits.
   procedure Test_Masked_Malformed is
      use Adi.Widget.Text_Input;
      W : constant Text_Input_Handle := Create_Handle;
      P : constant Text_Input_Handle := Create_Handle;

      procedure Check (What, Text : String; Stops : Positive) is
         function Mask (T : Text_Input_Handle) return String is
           (To_String (Only_Item (+T, Text_Part).Text_Content));
         function Same (Part : Part_Kind) return Boolean is
           (Only_Item (+W, Part).Geometry = Only_Item (+P, Part).Geometry);

         procedure Both (Code : SDL_Scancode; Mods : SDL_Keymod := 0) is
         begin
            Key (+W, Code, Mods);
            Key (+P, Code, Mods);
         end Both;

         procedure Reset is
         begin
            Set_Text (W, Text);
            Set_Text (P, [1 .. Stops => 'x']);
            Both (SDL_SCANCODE_HOME);
         end Reset;

         Masks, Carets, Selections, Clicks, Edits : Boolean := True;
         X : Pixel_Type;
      begin
         Reset;
         Masks := Mask (W) = Mask (P);
         for Stop in 0 .. Stops loop
            Reset;
            for K in 1 .. Stop loop
               Both (SDL_SCANCODE_RIGHT);
            end loop;
            Carets := Carets and then Same (Cursor_Part);
            X := Only_Item_X (+P, Cursor_Part);
            Both (SDL_SCANCODE_END, SDL_KMOD_SHIFT);
            Selections := Selections and then Same (Selected_Part);

            Reset;
            On_Mouse_Down (+W, X + 1.0, 20.0, Left_Button, 1);
            On_Mouse_Up (+W, X + 1.0, 20.0, Left_Button);
            Clicks := Clicks and then Only_Item_X (+W, Cursor_Part) = X;
            Both (SDL_SCANCODE_END, SDL_KMOD_SHIFT);
            Both (SDL_SCANCODE_DELETE);
            Edits := Edits and then Mask (W)'Length = Stop * Get_Password_Character (W)'Length;
         end loop;
         for Code of Scancodes'[SDL_SCANCODE_BACKSPACE, SDL_SCANCODE_DELETE] loop
            Reset;
            if Code = SDL_SCANCODE_BACKSPACE then
               Both (SDL_SCANCODE_END);
            end if;
            for K in 1 .. Stops loop
               Edits := Edits and then Get_Text (W) /= "";
               Both (Code);
               Edits := Edits and then Mask (W) = Mask (P) and then Same (Cursor_Part);
            end loop;
            Edits := Edits and then Get_Text (W) = "";
         end loop;
         Assert (Masks, What & ": a mask a caret stop");
         Assert (Carets, What & ": the caret");
         Assert (Selections, What & ": the selection");
         Assert (Clicks, What & ": a click");
         Assert (Edits, What & ": edits");
      end Check;
   begin
      Section ("a masked text input over malformed UTF-8");
      for Each of Handles'[+W, +P] loop
         Set_Geometry (Each, (X => 0.0, Y => 0.0, Width => 300.0, Height => 40.0));
         Set_State (Each, State_Focused, True);
      end loop;
      Set_Password_Mode (W, True);
      Set_Password_Mode (P, True);

      Check ("well formed", B (16#C3#) & B (16#A9#) & B (16#F0#) & B (16#9F#) & B (16#98#) & B (16#80#) & "b", 3);
      Check ("U+FFFF", B (16#EF#) & B (16#BF#) & B (16#BF#) & "b", 2);
      Check ("U+FEFF first", B (16#EF#) & B (16#BB#) & B (16#BF#) & "ab", 3);
      Check ("a stray continuation byte", "a" & B (16#80#), 1);
      Check ("a lead byte last", "a" & B (16#E2#), 2);
      Check ("a surrogate", "a" & B (16#ED#) & B (16#A0#) & B (16#80#) & "b", 3);

      Set_Text (W, "a" & B (16#80#) & NUL & B (16#C3#));
      Set_Text (P, "x");
      Assert (Only_Item (+W, Text_Part).Text_Content = Only_Item (+P, Text_Part).Text_Content,
              "the mask covers the text before a NUL");
   end Test_Masked_Malformed;

   --  A text input draws as one of the text to its NUL, and so does one
   --  drawn before and given that text, its text object kept.
   procedure Test_Text_Input_Draws is
      use Adi.Widget.Text_Input;
      use type Interfaces.Unsigned_64;
      W     : constant Text_Input_Handle := Create_Handle ("ab" & NUL & "cd");
      Plain : constant Text_Input_Handle := Create_Handle ("ab");
      Again : constant Text_Input_Handle := Create_Handle ("abc");
      First : constant Drawing := Draw (+Again);
   begin
      Assert (Draw (+W).Sum = Draw (+Plain).Sum,
              "an input of ""ab"" NUL ""cd"" draws as one of ""ab""");
      Set_Text (Again, "ab" & NUL & "cd");
      Assert (Draw (+Again).Sum = Draw (+Plain).Sum,
              "an input drawn, then given ""ab"" NUL ""cd"", draws as one of ""ab""");
      Set_Text (Again, "abc");
      Assert (Draw (+Again).Sum = First.Sum, "and given ""abc"" again, as before");
   end Test_Text_Input_Draws;

   ---------------------------------------------------------------------------
   --  Text editor: a line shows to its NUL, wrapped or not.
   ---------------------------------------------------------------------------

   procedure Test_Text_Editor is
      use Adi.Widget.Text_Editor;
      E : constant Text_Editor_Handle := Create_Handle ("ab" & NUL & "cd" & LF & "x");
      H : constant Widget_Handle := +E;
      P : constant Text_Editor_Handle := Create_Handle ("ab" & LF & "x");

      function Rows (H : Widget_Handle) return Natural is
         N : Natural := 0;
      begin
         Build_Items (H);
         for It of Get_Items_For_Part (H, Text_Part) loop
            if Length (It.Text_Content) > 0 then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Rows;

      X : array (0 .. 5) of Pixel_Type;
   begin
      Section ("a text editor over a NUL");
      for Each of Handles'[H, +P] loop
         Set_Geometry (Each, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));
         Set_State (Each, State_Focused, True);
      end loop;
      Assert (Rows (H) = 2, "a NUL starts no row: rows" & Rows (H)'Image);

      Key (H, SDL_SCANCODE_HOME, SDL_KMOD_CTRL);
      for C in 0 .. 5 loop
         X (C) := Only_Item_X (H, Cursor_Part);
         if C < 5 then
            Key (H, SDL_SCANCODE_RIGHT);
         end if;
      end loop;
      Key (+P, SDL_SCANCODE_HOME, SDL_KMOD_CTRL);
      Key (+P, SDL_SCANCODE_END);
      Assert (X (0) < X (1) and then X (1) < X (2) and then X (2) = Only_Item_X (+P, Cursor_Part),
              "the caret moves over what shows");
      Assert (X (3) = X (2) and then X (4) = X (2) and then X (5) = X (2),
              "and stays where it ends past the NUL");
      On_Mouse_Down (H, 290.0, 5.0, Left_Button, 1);
      On_Mouse_Up (H, 290.0, 5.0, Left_Button);
      On_Text_Input (H, "Q");
      Assert (Get_Text (E) = "abQ" & NUL & "cd" & LF & "x",
              "a click past the end of the line puts the caret where what shows ends: "
              & Image (Get_Text (E)));

      --  Narrow, the text to the NUL wraps, and the rest of the line
      --  stays with its last row rather than wrapping on rows that
      --  show nothing.
      Set_Text (E, "aa bb cc dd" & NUL & "ee ff gg hh ii jj");
      Set_Text (P, "aa bb cc dd");
      for Each of Handles'[H, +P] loop
         Set_Geometry (Each, (X => 0.0, Y => 0.0, Width => 40.0, Height => 300.0));
      end loop;
      Assert (Rows (H) = Rows (+P) and then Rows (H) > 1,
              "wrapped, it takes the rows of the text to its NUL:" & Rows (H)'Image
              & Rows (+P)'Image);
   end Test_Text_Editor;

   ---------------------------------------------------------------------------
   --  A page: its NULs never reach a measure, so it lays out the same
   --  each time, as the page without them.
   ---------------------------------------------------------------------------

   procedure Test_Page is
      use Adi.Widget.Html_View;
      Page  : constant Html_View_Handle := Create_Handle;
      Plain : constant Html_View_Handle := Create_Handle;

      --  Each text item's text and box, in order.
      function Layout_Of (V : Html_View_Handle; Source : String) return Unbounded_String is
         R : Unbounded_String;
      begin
         Set_HTML (V, Source);
         Set_Geometry (+V, (X => 0.0, Y => 0.0, Width => 300.0, Height => 200.0));
         Build_Items (+V);
         for I in 1 .. Item_Count (+V) loop
            declare
               It : constant Item := Get_Item (+V, I);
            begin
               if It.Kind = Text_Item then
                  Append (R, It.Text_Content);
                  Append (R, It.Geometry.X'Image & It.Geometry.Width'Image
                             & It.Geometry.Height'Image & LF);
               end if;
            end;
         end loop;
         return R;
      end Layout_Of;

      Expected : constant Unbounded_String := Layout_Of (Plain, "<p>nm x</p>");
      Steady   : Boolean := True;
   begin
      Section ("a page's NUL");
      for K in 1 .. 5 loop
         Steady := Steady and then Layout_Of (Page, "<p>n" & NUL & "m x</p>") = Expected;
      end loop;
      Assert (Length (Expected) > 0 and then Steady,
              "a page with a NUL in its text lays out as the page without it, every time:"
              & LF & To_String (Layout_Of (Page, "<p>n" & NUL & "m x</p>")) & "expected:"
              & LF & To_String (Expected));
   end Test_Page;

   ---------------------------------------------------------------------------
   --  SDL_ttf reads the byte after the length it is given where a wrapped
   --  line's trailing white space ends: every text it gets is terminated.
   --  The texts here are carved from a buffer of 'x', so the byte after
   --  each is never a NUL by chance.
   ---------------------------------------------------------------------------

   type String_Access is access String;
   Carved : constant String_Access := new String'(1 .. 8192 => 'x');

   --  Text at the start of Carved, followed by 'x': its length.
   function Carve (Text : String) return Positive is
   begin
      Carved (1 .. Text'Length) := Text;
      Carved (Text'Length + 1 .. Carved'Last) := [others => 'x'];
      return Text'Length;
   end Carve;

   function Wrap_Texts return Text_Vectors.Vector is
      R : Text_Vectors.Vector;
   begin
      R.Append ("Save changes ");
      R.Append ("aaa bbb    ");
      R.Append ("Hello world. ");
      for K in 1 .. 8 loop
         R.Append ("word word" & [1 .. K => ' ']);
         R.Append ("word word" & [1 .. K => ASCII.HT]);
      end loop;
      R.Append ("word word" & LF);
      R.Append ("word word " & LF & " ");
      R.Append ("abc " & B (16#E2#) & B (16#82#));
      R.Append ("abc " & B (16#F0#) & B (16#9F#) & B (16#98#));
      R.Append ("abc" & B (16#C3#));
      return R;
   end Wrap_Texts;

   procedure Test_Wrap_Tails is
      use type Ada.Calendar.Time;
      Start : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Texts : constant Text_Vectors.Vector := Wrap_Texts;
      Sound : Boolean := True;

      function Column (Wd : Pixel_Type) return Part_Style_Array is
         R : constant Style_Rules :=
           (Display => Set (Flex), Flex_Direction => Set (Column), Align_Items => Set (Stretch),
            Width => Set (Size (Px (Float (Wd)))), others => <>);
      begin
         return [Main_Part => (Style => From (R).Build, Enabled => True), others => <>];
      end Column;
   begin
      Section ("texts ending in white space or a cut sequence, wrapped at every width");
      for T of Texts loop
         declare
            N : constant Positive := Carve (T);
         begin
            for Width in 1 .. 200 loop
               Sound := Sound
                 and then Adi.Font.Measure_Text_Wrapped
                            (Attrs, Carved (1 .. N), Pixel_Type (Width)).Height > 0.0;
            end loop;
            Sound := Sound
              and then Adi.Font.Measure_Text (Attrs, Carved (1 .. N)).Width > 0.0
              and then Adi.Font.Measure_Text (Attrs, Carved (1 .. N), RTL => True).Width > 0.0
              and then Adi.Font.Measure_Min_Text_Width (Attrs, Carved (1 .. N)) > 0.0;
         end;
      end loop;
      Assert (Sound, "every wrapped measure returns, with a height");

      for T of Texts loop
         for Width in 1 .. 200 loop
            if T = Texts.First_Element or else Width mod 9 = 0 or else Width in 20 .. 80 then
               declare
                  P : Widget_Handle := Adi.Widget.Box."+" (Adi.Widget.Box.Create_Handle);
                  L : constant Widget_Handle := Label_Of (T);
               begin
                  Set_Part_Styles (P, Column (Pixel_Type (Width)));
                  Add_Child (P, L);
                  Set_Geometry (P, (0.0, 0.0, Pixel_Type (Width), 400.0));
                  Layout (P);
                  Sound := Sound and then Get_Geometry (L).Height > 0.0;
                  Destroy (P);
               end;
            end if;
         end loop;
      end loop;
      Assert (Sound, "and every wrapping label lays out");

      --  Texts about the stack copy's size and past it, ending in white
      --  space, carved: what each measures agrees with its parts.
      for Len of Naturals'[255, 256, 257, 300, 5_000] loop
         declare
            Text  : String (1 .. Len);
            N     : Positive;
            Split : Positive;
         begin
            for I in Text'Range loop
               Text (I) := (if I mod 5 = 0 or else I > Len - 3 then ' ' else 'w');
            end loop;
            N := Carve (Text);
            Split := (Len / 2) - (Len / 2) mod 5;
            declare
               Whole : constant Size_2D := Adi.Font.Measure_Text (Attrs, Carved (1 .. N));
               Left  : constant Size_2D := Adi.Font.Measure_Text (Attrs, Carved (1 .. Split));
               Right : constant Size_2D := Adi.Font.Measure_Text (Attrs, Carved (Split + 1 .. N));
               Shaped : constant Size_2D :=
                 Adi.Font.Measure_Text (Attrs, Carved (1 .. N), RTL => False);
               Wrapped : constant Size_2D :=
                 Adi.Font.Measure_Text_Wrapped (Attrs, Carved (1 .. N), 200.0);
            begin
               Assert (Whole.Width > 0.0 and then Same (Whole, Shaped)
                       and then abs (Whole.Width - (Left.Width + Right.Width)) <= 2.0,
                       Len'Image & " bytes: measured whole, as a text object, and in two"
                       & " halves alike:" & Image (Whole) & Image (Shaped)
                       & Left.Width'Image & Right.Width'Image);
               Assert (Wrapped.Width <= 200.0 and then Wrapped.Height > Whole.Height,
                       Len'Image & " bytes: wrapped at 200 px, on lines:" & Image (Wrapped));
            end;
         end;
      end loop;
      declare
         A256 : constant Size_2D := Adi.Font.Measure_Text (Attrs, Carved (1 .. Carve ([1 .. 256 => 'a'])));
         A257 : constant Size_2D := Adi.Font.Measure_Text (Attrs, Carved (1 .. Carve ([1 .. 257 => 'a'])));
         A1   : constant Size_2D := Adi.Font.Measure_Text (Attrs, "a");
      begin
         Assert (abs (A257.Width - (A256.Width + A1.Width)) <= 1.0,
                 "257 a's measure as 256 and one more:" & Image (A257) & Image (A256) & Image (A1));
      end;
      Assert (Ada.Calendar.Clock - Start < Hang_Guard, "within the hang guard");
   end Test_Wrap_Tails;

   --  The copy Adi.C_Text hands C: exact, terminated, its length right,
   --  on the stack and on the heap; an exception from the call goes
   --  through it; one inside another. What a heap copy leaves held is
   --  counted in a development build (a release build counts nothing).
   procedure Test_C_Text is
      Exact  : Boolean := True;
      Heaped : constant Natural := Adi.C_Text_Testing.Heap_Copies;

      procedure Fill (N : Natural) is
      begin
         for I in 1 .. N loop
            Carved (I) := B (97 + I mod 26);
         end loop;
         Carved (N + 1 .. Carved'Last) := [others => 'x'];
      end Fill;
   begin
      Section ("the copy C is given");
      for N in 0 .. 600 loop
         Fill (N);
         Exact := Exact and then Adi.C_Text_Testing.Copy_Is_Exact (Carved (1 .. N));
         if N > 0 then
            Carved (1) := NUL;
            Exact := Exact and then Adi.C_Text_Testing.Copy_Is_Exact (Carved (1 .. N));
            Fill (N);
            Carved (N) := NUL;
            Exact := Exact and then Adi.C_Text_Testing.Copy_Is_Exact (Carved (1 .. N));
            Fill (N);
            Carved ((N + 1) / 2) := NUL;
            Exact := Exact and then Adi.C_Text_Testing.Copy_Is_Exact (Carved (1 .. N));
         end if;
      end loop;
      Assert (Exact, "for 0 .. 600 bytes, a NUL first, last, in the middle or none:"
              & " the bytes to it, a NUL after them, and their count");
      Assert ((for all N of Naturals'[10, 256, 257, 5_000] => Adi.C_Text_Testing.Raise_Propagates (N)),
              "a call raising at 10, 256, 257 and 5,000 bytes: the exception reaches the caller");
      Assert (Adi.C_Text_Testing.Nested_Is_Exact ([1 .. 10 => 'o'], [1 .. 300 => 'i'])
              and then Adi.C_Text_Testing.Nested_Is_Exact ([1 .. 300 => 'o'], [1 .. 10 => 'i'])
              and then Adi.C_Text_Testing.Nested_Is_Exact ([1 .. 257 => 'o'], [1 .. 5_000 => 'i'])
              and then Adi.C_Text_Testing.Nested_Is_Exact ([1 .. 256 => 'o'], [1 .. 256 => 'i']),
              "one inside another, each copy exact");
      Assert (Adi.C_Text_Testing.Heap_Copies = Heaped, "and no heap copy is left held");
   end Test_C_Text;


   --  Null ranges, wherever their bounds are: the empty text.
   procedure Test_Null_Ranges is
      S     : constant String_Access := new String'("abcdef");
      High  : constant String_Access := new String'(Positive'Last - 2 .. Positive'Last => 'a');
      Sound : Boolean := True;

      procedure Check (T : String) is
      begin
         Sound := Sound
           and then Same (Adi.Font.Measure_Text (Attrs, T), (0.0, 0.0))
           and then Same (Adi.Font.Measure_Text (Attrs, T, RTL => True), (0.0, 0.0))
           and then Same (Adi.Font.Measure_Text_Wrapped (Attrs, T, 50.0), (0.0, 0.0))
           and then Adi.Font.Measure_Min_Text_Width (Attrs, T) = 0.0;
      end Check;
   begin
      Section ("a null range measures as the empty text");
      Check (S (1 .. 0));
      Check (S (1 .. -1));
      Check (S (5 .. 2));
      Check (High (Positive'Last .. Positive'Last - 1));
      Check (High (Positive'Last .. Positive'Last - 5));
      Assert (Sound, "1 .. 0, 1 .. -1, 5 .. 2 and at Positive'Last: 0 x 0");
      High (Positive'Last) := NUL;
      Assert (Same (Adi.Font.Measure_Text (Attrs, High.all), Adi.Font.Measure_Text (Attrs, "aa"))
              and then Same (Adi.Font.Measure_Text_Wrapped (Attrs, High.all, 50.0),
                             Adi.Font.Measure_Text_Wrapped (Attrs, "aa", 50.0)),
              "a text whose bounds end at Positive'Last measures to its NUL");
   end Test_Null_Ranges;

   --  An SVG source ending mid-token, carved: plutosvg refuses it, and
   --  draws the whole one (that it reads nothing past either is seen
   --  under valgrind).
   procedure Test_SVG_Cut is
      Whole : constant String :=
        "<svg xmlns=""http://www.w3.org/2000/svg"" width=""4"" height=""4"">"
        & "<rect width=""1"" height=""1""/></svg>";
      Cut   : constant Positive := Whole'Length - 18;
      W, H  : Pixel_Type;
   begin
      Section ("an svg source cut mid-token");
      declare
         O : constant Adi.Image.Image_Owner :=
           Adi.Image.Load_SVG_From_String (Carved (1 .. Carve (Whole (1 .. Cut))));
      begin
         Assert (not Adi.Image.Is_Valid (Adi.Image.To_Handle (O)),
                 "cut inside its rect tag, it is refused");
      end;
      declare
         O : constant Adi.Image.Image_Owner :=
           Adi.Image.Load_SVG_From_String (Carved (1 .. Carve (Whole)));
      begin
         Adi.Image.Get_Size (Adi.Image.To_Handle (O), W, H);
         Assert (Adi.Image.Is_Valid (Adi.Image.To_Handle (O)) and then W = 4.0 and then H = 4.0,
                 "whole, it draws at 4 x 4:" & W'Image & H'Image);
      end;
   end Test_SVG_Cut;

   procedure Test_Text_Buffer is
      use Adi.Text_Buffer;
      Buf : Text_Buffer;
      S, E : Position;
      Has : Boolean;
   begin
      Section ("a text buffer keeps and edits NULs as bytes");
      Set_Text (Buf, "a" & NUL & "b" & LF & NUL);
      Assert (Get_Line_Count (Buf) = 2 and then Get_Line (Buf, 1) = "a" & NUL & "b"
              and then Get_Line (Buf, 2) = [1 => NUL],
              "the lines hold their NULs");
      Set_Caret (Buf, (Line => 1, Column => 0));
      Move_Right (Buf);
      Move_Right (Buf);
      Assert (Get_Caret (Buf) = (Line => 1, Column => 2), "the caret steps over a NUL as a byte");
      Move_Left (Buf, Extend_Selection => True);
      Get_Selection_Range (Buf, S, E, Has);
      Assert (Has and then S = (Line => 1, Column => 1) and then E = (Line => 1, Column => 2)
              and then Get_Selected_Text (Buf) = [1 => NUL],
              "and selects it");
      Delete_Backward (Buf);
      Assert (Get_Text (Buf) = "ab" & LF & NUL, "and deletes it");
      Assert (Undo (Buf) and then Get_Text (Buf) = "a" & NUL & "b" & LF & NUL,
              "undo puts it back");
   end Test_Text_Buffer;

begin
   Start_Suite ("Text Nul Test");

   if not Boolean (Adi.SDL.SDL_Init (Adi.SDL.SDL_INIT_VIDEO))
     or else not Boolean (Adi.SDL.TTF.TTF_Init)
   then
      Assert (False, "SDL and SDL_ttf initialise");
      Finish;
      return;
   end if;
   Adi.Font.Set_Default_Font
     (Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"));
   Attrs := Adi.Font.Make_Attributes
     (Family     => Adi.Font.Load ("vendor/open-sans/static/OpenSans-Regular.ttf"),
      Size       => 16.0,
      Weight     => Adi.CSS_Styles.Default_Font_Weight,
      Style      => Adi.CSS_Styles.Default_Font_Style,
      Decoration => Adi.CSS_Styles.Default_Text_Decoration);

   Test_Measures;
   Test_Text_Buffer;
   Test_Text_Input;
   Test_Masked_Malformed;
   Test_Text_Editor;
   Test_Page;
   Test_Null_Ranges;
   Test_C_Text;
   Test_Wrap_Tails;
   Test_SVG_Cut;

   Canvas := SDL_CreateSurface (int (Canvas_W), int (Canvas_H), SDL_PIXELFORMAT_RGBA32);
   Assert (Canvas /= null, "SDL provides a surface");
   if Canvas /= null then
      Renderer := SDL_CreateSoftwareRenderer (Canvas);
      Assert (Renderer /= null, "SDL provides a software renderer");
      if Renderer /= null then
         Adi.Render.Create (Ctx, Renderer);
         Test_Labels;
         Test_Text_Input_Draws;
         Adi.Render.Destroy (Ctx);
         SDL_DestroyRenderer (Renderer);
      end if;
      SDL_DestroySurface (Canvas);
   end if;
   New_Line;
   Finish;
end Text_Nul_Test;
