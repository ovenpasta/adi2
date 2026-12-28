--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL.Events;
with Adi.Widget;
with Adi.Widget.Button;
with Adi.Widget.Html_View;
with Adi.Widget.Label;
with Adi.Widget.RLottie;
with Adi.Widget.Text_Input;
with Adi.Window;

with Browser_Trust;
with Browser_URLs;

--  The browser on the main thread: what is shown, the history, the
--  address and status bars, and the page's stylesheets and images as
--  they arrive. A page brings at most Max_Stylesheets sheets and
--  Max_Images images, Max_Page_Bytes over all of them, decoding to
--  Max_Page_Pixels at most; a secure page loads nothing over http.
--  A page's declared refresh (<meta http-equiv="refresh">) is followed
--  as Browser_URLs.Follows_Refresh decides, as a redirect: it replaces
--  the page in the history, and the redirects and refreshes one
--  navigation follows together are at most Browser_Net.Max_Redirects.
--  A page the view cannot display, or whose result raises as it is
--  taken, is dropped and Browser_Pages.Failure_Page shown in its place:
--  the status line says so, what the page still waits for is cancelled,
--  and the history and address bar stay as they are.
package Browser_Session is

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  Stylesheets, imported ones included, and images one page asks
   --  for: past them, the rest are not fetched.
   Max_Stylesheets : constant := 64;
   Max_Images      : constant := 256;
   --  Bytes one page brings, itself and all it asks for: past it, the
   --  rest are not fetched.
   Max_Page_Bytes  : constant := 64 * 2**20;
   --  Pixels a page's images decode to, all together: past it, an image
   --  is not decoded.
   Max_Page_Pixels : constant := 32 * 2**20;

   procedure Attach
     (View    : Adi.Widget.Html_View.Html_View_Handle;
      Address : Adi.Widget.Text_Input.Text_Input_Handle;
      Status  : Adi.Widget.Label.Label_Handle;
      Back, Forward, Reload : Adi.Widget.Button.Button_Handle;
      Spinner : Adi.Widget.RLottie.RLottie_Handle;
      Find_Bar    : Adi.Widget.Widget_Handle;
      Find_Field  : Adi.Widget.Text_Input.Text_Input_Handle;
      Find_Result : Adi.Widget.Label.Label_Handle;
      Default_CSS : String);

   --  The address bar's text, read as Browser_URLs.Classify reads it:
   --  an address goes there, anything else is searched for. An address
   --  given without a scheme whose host does not resolve offers a search
   --  for the text instead; nothing typed reaches the search engine
   --  unless it was read as a search or the reader asks.
   procedure Go_To_Typed;
   procedure Go_To_Input (Text : String);
   procedure Go_To (URL : String);

   --  The search engine: a URL with %s where the query goes, as
   --  Browser_URLs.Search_URL fills it; Default_Search_Engine at first.
   procedure Set_Search_Engine (Template : String)
     with Pre => Browser_URLs.Is_Search_Template (Template);
   function Search_Engine return String;

   --  The trust anchors for every fetch (Browser_Net.Set_Trust); the
   --  start page's status line says which.
   procedure Set_Trust (Trust : Browser_Trust.Choice);

   procedure Back;
   procedure Forward;
   procedure Reload;

   --  Cancels the page and everything it is still fetching, keeping what
   --  is shown. A page that had not arrived leaves the history and the
   --  address bar as they were before it. The Reload button does this
   --  while anything is loading.
   procedure Stop;

   --  Each frame: lays the page out again for images that came in since,
   --  at most every Relayout_Interval while they keep coming, and no
   --  sooner than three times the last layout took, so a slow page leaves
   --  the window answering most of the time.
   procedure Tick (W : Adi.Window.Window_Handle);
   Relayout_Interval : constant Duration := 0.4;

   --  The browser's own start page.
   procedure Show_Start;

   --  Button callbacks.
   procedure On_Back (W : Adi.Widget.Widget_Handle);
   procedure On_Forward (W : Adi.Widget.Widget_Handle);
   procedure On_Reload (W : Adi.Widget.Widget_Handle);
   procedure On_Go (W : Adi.Widget.Widget_Handle);

   --  Find in page. The window's keys: Ctrl+F opens the bar, Escape closes
   --  it, and in its field Enter goes to the next match and Shift+Enter
   --  to the previous. A change of the field's text finds as it is typed.
   procedure On_Key
     (Scancode : Adi.SDL.Events.SDL_Scancode;
      Keycode  : Adi.SDL.Events.SDL_Keycode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean;
      Handled  : in out Boolean);
   procedure On_Find_Changed (W : Adi.Widget.Widget_Handle; Text : String);

end Browser_Session;
