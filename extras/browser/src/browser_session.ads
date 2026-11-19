--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.Widget;
with Adi.Widget.Button;
with Adi.Widget.Html_View;
with Adi.Widget.Label;
with Adi.Widget.RLottie;
with Adi.Widget.Text_Input;
with Adi.Window;

--  The browser on the main thread: what is shown, the history, the
--  address and status bars, and the page's stylesheets and images as
--  they arrive. A page brings at most Max_Stylesheets sheets and
--  Max_Images images, Max_Page_Bytes over all of them, decoding to
--  Max_Page_Pixels at most; a secure page loads nothing over http.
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
      Default_CSS : String);

   --  The address bar's text, as a URL; https:// if it names no scheme.
   procedure Go_To_Typed;
   procedure Go_To (URL : String);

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

end Browser_Session;
