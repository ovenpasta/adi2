pragma Ada_2022;

with Ada.Directories;
with Ada.Environment_Variables;
with Adi.Core;              use Adi.Core;
with Adi.CSS_Styles;        use Adi.CSS_Styles;
with Adi.SDL;               use Adi.SDL;
with Adi.SDL.Events;        use Adi.SDL.Events;
with Adi.SDL.TTF;
with Adi.Widget;            use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Button;
with Adi.Widget.Text_Editor;
with Adi.Widget.Text_Input;
with Adi.Widget.Integer_Slider;
with Adi.Widget.Label;
with Adi.Widget.List_Box;
with Adi.Build_Target;
with Adi.Widget_Styles;     use Adi.Widget_Styles;
with Adi.Window;
with Test_Support;          use Test_Support;

--  The keys scroll what the focused widget does not act on, as a
--  browser does: from the focus, or where the last press landed, up to
--  the nearest widget that can still move that way.

procedure Scroll_Keys_Test is

   use type Adi.Widget.Box.Box_Handle;
   use type Adi.Widget.Button.Button_Handle;
   use type Adi.Widget.Text_Editor.Text_Editor_Handle;

   Eps : constant Pixel_Type := 0.01;

   procedure Assert_Close
     (Actual, Expected : Pixel_Type; Message : String) is
   begin
      Assert (abs (Actual - Expected) <= Eps,
              Message & " (got" & Actual'Image
              & ", expected" & Expected'Image & ")");
   end Assert_Close;

   function New_Box (Style : Widget_Style) return Widget_Handle is
      B : constant Widget_Handle := +Adi.Widget.Box.Create_Handle;
   begin
      Set_Part_Style (B, Main_Part, Style);
      return B;
   end New_Box;

   package Int_Slider is new Adi.Widget.Integer_Slider (Integer);
   package Label_List is new Adi.Widget.List_Box
     (Adi.Widget.Label.Label_Widget);

   Root   : Widget_Handle;
   Win    : Adi.Window.Window_Handle;
   Page   : Widget_Handle;
   Inner  : Widget_Handle;
   Button : Widget_Handle;
   Editor : Widget_Handle;
   Plain  : Widget_Handle;

   Page_H : constant Pixel_Type := 200.0;

   --  Chromium's steps (cc/input/scroll_utils.h): a line of 40, a page
   --  of 87.5% of the viewport, or on macOS the viewport less 40 if that
   --  is more; at scale 1.
   Line : constant Pixel_Type := 40.0;
   Page_Step : constant Pixel_Type :=
     (if Adi.Build_Target."=" (Adi.Build_Target.Platform,
                               Adi.Build_Target.macOS)
      then Pixel_Type'Max (0.875 * Page_H, Page_H - 40.0)
      else 0.875 * Page_H);

   procedure Key (Scancode : SDL_Scancode; Mods : SDL_Keymod := 0) is
   begin
      Adi.Window.On_Key_Down (Win, Scancode, 0, Mods, False);
      Adi.Window.On_Key_Up (Win, Scancode, Mods, False);
   end Key;

   --  A page scrolling both ways holds, from the top, a plain box, a
   --  button, an editor, an inner box scrolling down, and room below.
   Input  : Widget_Handle;
   Slider : Widget_Handle;
   List   : Widget_Handle;

   procedure Open is
      Wide : constant Widget_Handle :=
        New_Box (Style_Of .Width (Size (Px (900.0)))
                          .Height (Size (Px (600.0)))
                          .Min_Height (Size (Px (600.0))) .Build);
      Item : constant Widget_Style :=
        Style_Of .Height (Size (Px (40.0))) .Min_Height (Size (Px (40.0)))
                 .Build;
   begin
      Root :=
        New_Box (Style_Of .Display (Flex) .Flex_Direction (Column) .Build);
      Page :=
        New_Box (Style_Of .Overflow_X (Overflow_Auto)
                          .Overflow_Y (Overflow_Auto)
                          .Height (Size (Px (Float (Page_H))))
                          .Min_Height (Size (Px (Float (Page_H)))) .Build);
      Plain := New_Box (Item);
      Button := +Adi.Widget.Button.Create_Handle ("Press");
      Set_Part_Style (Button, Main_Part, Item);
      Editor := +Adi.Widget.Text_Editor.Create_Handle ("one" & ASCII.LF & "two");
      Set_Part_Style (Editor, Main_Part, Item);
      Inner :=
        New_Box (Style_Of .Overflow_Y (Overflow_Auto)
                          .Height (Size (Px (40.0)))
                          .Min_Height (Size (Px (40.0))) .Build);
      Add_Child (Inner,
                 New_Box (Style_Of .Height (Size (Px (100.0)))
                                   .Min_Height (Size (Px (100.0))) .Build));
      Add_Child (Page, Plain);
      Add_Child (Page, Button);
      Add_Child (Page, Editor);
      Add_Child (Page, Inner);
      Input := Adi.Widget.Text_Input."+" (Adi.Widget.Text_Input.Create_Handle ("text"));
      Set_Part_Style (Input, Main_Part, Item);
      Slider := Int_Slider."+" (Int_Slider.Create_Handle (0, 100, 50));
      Set_Part_Style (Slider, Main_Part, Item);
      List := Label_List."+" (Label_List.Create_Handle);
      Set_Part_Style (List, Main_Part, Item);
      Add_Child (Page, Input);
      Add_Child (Page, Slider);
      Add_Child (Page, List);
      Add_Child (Page, Wide);
      Add_Child (Root, Page);
      Win := Adi.Window.Create_Window_Handle ("Keys", (300.0, 300.0));
      Adi.Window.Set_Enforce_Layout_Min_Size (Win, False);
      Adi.Window.Set_Root (Win, Root);
      Adi.Window.Render (Win);
   end Open;

   procedure Reset is
   begin
      Set_Scroll_Offset_X (Page, 0.0);
      Set_Scroll_Offset_Y (Page, 0.0);
      Set_Scroll_Offset_Y (Inner, 0.0);
      Adi.Window.Render (Win);
   end Reset;

   procedure Test_Nothing_Focused is
   begin
      Section ("with nothing focused, from where the last press landed");
      Key (SDL_SCANCODE_DOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0,
                    "before any press, there is nothing to scroll from");

      --  A press on the plain box, which takes no focus.
      Adi.Window.On_Mouse_Down (Win, 20.0, 20.0, Left_Button, 1);
      Adi.Window.On_Mouse_Up (Win, 20.0, 20.0, Left_Button);
      Assert (not Is_Valid (Adi.Window.Get_Focus_Handle (Win)),
              "the press focuses nothing");
      Key (SDL_SCANCODE_DOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), Line,
                    "Down scrolls the page a line");
      Key (SDL_SCANCODE_UP);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0, "Up a line back");
      Key (SDL_SCANCODE_RIGHT);
      Assert_Close (Get_Scroll_Offset_X (Page), Line,
                    "Right scrolls it a line across");
      Key (SDL_SCANCODE_LEFT);
      Assert_Close (Get_Scroll_Offset_X (Page), 0.0, "Left a line back");
      Key (SDL_SCANCODE_PAGEDOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), Page_Step,
                    "Page Down scrolls 87.5% of the viewport");
      Key (SDL_SCANCODE_PAGEUP);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0, "Page Up as much back");
      Key (SDL_SCANCODE_SPACE);
      Assert_Close (Get_Scroll_Offset_Y (Page), Page_Step,
                    "Space pages down");
      Key (SDL_SCANCODE_SPACE, SDL_KMOD_SHIFT);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0, "Shift+Space up");
      Key (SDL_SCANCODE_END);
      Assert_Close (Get_Scroll_Offset_Y (Page), Get_Scroll_Max_Offset_Y (Page),
                    "End goes to the bottom");
      Key (SDL_SCANCODE_HOME, SDL_KMOD_CTRL);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0, "Ctrl+Home to the top");
      Assert_Close (Get_Scroll_Offset_X (Page), 0.0,
                    "and nothing goes across by the page or to an end");

      Key (SDL_SCANCODE_DOWN, SDL_KMOD_SHIFT);
      Key (SDL_SCANCODE_PAGEDOWN, SDL_KMOD_SHIFT);
      Key (SDL_SCANCODE_RIGHT, SDL_KMOD_CTRL);
      Key (SDL_SCANCODE_SPACE, SDL_KMOD_CTRL);
      Assert_Close (Get_Scroll_Offset_Y (Page) + Get_Scroll_Offset_X (Page),
                    0.0, "Shift, or Ctrl but on Home and End, stops them");
      Key (SDL_SCANCODE_DOWN, SDL_KMOD_ALT);
      Assert_Close (Get_Scroll_Offset_Y (Page), Page_Step,
                    "Alt makes Down a page key");
      Reset;
   end Test_Nothing_Focused;

   procedure Test_Focused_Widget_First is
   begin
      Section ("a focused widget keeps its keys");
      Adi.Window.Set_Focus (Win, Button);
      Key (SDL_SCANCODE_SPACE);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0,
                    "Space presses a focused button and scrolls nothing");
      Key (SDL_SCANCODE_DOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), Line,
                    "a key it leaves scrolls its page");
      Reset;

      Adi.Window.Set_Focus (Win, Editor);
      Key (SDL_SCANCODE_PAGEDOWN);
      Key (SDL_SCANCODE_DOWN);
      Key (SDL_SCANCODE_SPACE);
      Assert_Close (Get_Scroll_Offset_Y (Page), 0.0,
                    "an editor keeps Page Down, arrows and Space");
      Reset;
   end Test_Focused_Widget_First;

   --  The keys each focused widget takes scroll nothing around it.
   procedure Test_Taken_Keys_Do_Not_Scroll is
      type Key_List is array (Positive range <>) of SDL_Scancode;
      procedure Check (Target : Widget_Handle; Keys : Key_List;
                       What : String) is
      begin
         Adi.Window.Set_Focus (Win, Target);
         for K of Keys loop
            Key (K);
         end loop;
         Assert (Get_Scroll_Offset_Y (Page) = 0.0
                   and then Get_Scroll_Offset_X (Page) = 0.0,
                 What & " keeps its keys, the page moved"
                 & Get_Scroll_Offset_X (Page)'Image
                 & Get_Scroll_Offset_Y (Page)'Image);
         Reset;
      end Check;
   begin
      Section ("what a focused widget takes, it keeps");
      Check (Button, [SDL_SCANCODE_SPACE, SDL_SCANCODE_RETURN], "a button");
      Check (Input, [SDL_SCANCODE_UP, SDL_SCANCODE_DOWN, SDL_SCANCODE_LEFT,
                     SDL_SCANCODE_RIGHT, SDL_SCANCODE_HOME, SDL_SCANCODE_END,
                     SDL_SCANCODE_PAGEUP, SDL_SCANCODE_PAGEDOWN,
                     SDL_SCANCODE_SPACE], "a text input");
      Check (List, [SDL_SCANCODE_UP, SDL_SCANCODE_DOWN, SDL_SCANCODE_LEFT,
                    SDL_SCANCODE_RIGHT, SDL_SCANCODE_HOME, SDL_SCANCODE_END,
                    SDL_SCANCODE_PAGEUP, SDL_SCANCODE_PAGEDOWN], "a list");
      Check (Slider, [SDL_SCANCODE_UP, SDL_SCANCODE_DOWN, SDL_SCANCODE_LEFT,
                      SDL_SCANCODE_RIGHT, SDL_SCANCODE_HOME, SDL_SCANCODE_END],
             "a slider");
      Adi.Window.Set_Focus (Win, Slider);
      Key (SDL_SCANCODE_PAGEDOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), Page_Step,
                    "and what a slider leaves, Page Down, scrolls");
      Reset;
      Adi.Window.Set_Focus (Win, Null_Handle);
   end Test_Taken_Keys_Do_Not_Scroll;

   --  A press's widget that has since gone leaves the keys to the key
   --  root, here scrolling down itself.
   procedure Test_Gone_Anchor is
      Gone : Widget_Handle :=
        New_Box (Style_Of .Height (Size (Px (30.0)))
                          .Min_Height (Size (Px (30.0))) .Build);
   begin
      Section ("a press on a widget since destroyed");
      Add_Child (Root, Gone);
      Adi.Window.Render (Win);
      Adi.Window.On_Mouse_Down (Win, 20.0, Page_H + 15.0, Left_Button, 1);
      Adi.Window.On_Mouse_Up (Win, 20.0, Page_H + 15.0, Left_Button);
      Remove_Child (Root, Gone);
      Destroy (Gone);
      Set_Part_Style
        (Root, Main_Part,
         Style_Of .Display (Flex) .Flex_Direction (Column)
                  .Overflow_Y (Overflow_Auto) .Build);
      Add_Child (Root, New_Box (Style_Of .Height (Size (Px (800.0)))
                                         .Min_Height (Size (Px (800.0)))
                                         .Build));
      Adi.Window.Render (Win);
      Key (SDL_SCANCODE_DOWN);
      Assert_Close (Get_Scroll_Offset_Y (Root), Line,
                    "the keys scroll from the key root");
      Assert (Get_Scroll_Offset_Y (Inner) = 0.0
                and then Get_Scroll_Offset_Y (Page) = 0.0,
              "and not from where the gone widget was");
   end Test_Gone_Anchor;

   procedure Test_Keys_Chain is
   begin
      Section ("the nearest that can still move that way");
      Adi.Window.On_Mouse_Down (Win, 20.0, 140.0, Left_Button, 1);
      Adi.Window.On_Mouse_Up (Win, 20.0, 140.0, Left_Button);
      Key (SDL_SCANCODE_DOWN);
      Assert (Get_Scroll_Offset_Y (Inner) > 0.0
                and then Get_Scroll_Offset_Y (Page) = 0.0,
              "a press in the inner box: Down scrolls it first");
      Key (SDL_SCANCODE_END);
      Assert_Close (Get_Scroll_Offset_Y (Inner), Get_Scroll_Max_Offset_Y (Inner),
                    "End takes it to its bottom");
      Key (SDL_SCANCODE_DOWN);
      Assert_Close (Get_Scroll_Offset_Y (Page), Line,
                    "at its end the page takes the key");
      Key (SDL_SCANCODE_RIGHT);
      Assert_Close (Get_Scroll_Offset_X (Page), Line,
                    "and the inner box, scrolling only down, passes Right");
      Reset;
   end Test_Keys_Chain;

   procedure Init is
      Font : constant String := "vendor/open-sans/static/OpenSans-Regular.ttf";
      Ok   : Adi.SDL.C_bool;
   begin
      if not Ada.Environment_Variables.Exists ("ADI_FALLBACK_FONT")
        and then Ada.Directories.Exists (Font)
      then
         Ada.Environment_Variables.Set ("ADI_FALLBACK_FONT", Font);
      end if;
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
      Ok := SDL_Init (SDL_INIT_VIDEO or SDL_INIT_EVENTS);
      Assert (Boolean (Ok), "SDL_Init succeeds");
      Ok := Adi.SDL.TTF.TTF_Init;
      Assert (Boolean (Ok), "TTF_Init succeeds");
      Set_Scroll_Inertia_Enabled (False);
   end Init;

begin
   Start_Suite ("Scroll Keys Test");
   Init;
   Open;
   Test_Nothing_Focused;
   Test_Focused_Widget_First;
   Test_Keys_Chain;
   Test_Taken_Keys_Do_Not_Scroll;
   Test_Gone_Anchor;
   Adi.Window.Destroy (Win);
   Finish;
end Scroll_Keys_Test;
