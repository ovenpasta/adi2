--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Exceptions;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Real_Time;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with System.Storage_Elements;

with Adi.Assets;
with Adi.Core;
with Adi.HTML_Refresh;
with Adi.Image;
with Adi.Log;
with Adi.OS;
with Adi.Widget.Context_Menu;

with Browser_History;
with Browser_Net;
with Browser_Pages;

package body Browser_Session is

   use Adi.Widget.Html_View;
   use type Ada.Containers.Count_Type;
   use type Adi.Core.Pixel_Type;

   package String_Sets is new Ada.Containers.Indefinite_Hashed_Sets
     (String, Ada.Strings.Hash, "=");
   package Sheet_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (String, String, Ada.Strings.Hash, "=");
   package Image_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (String, Adi.Image.Image_Owner, Ada.Strings.Hash, "=", Adi.Image."=");

   View_H    : Html_View_Handle;
   Address_H : Adi.Widget.Text_Input.Text_Input_Handle;
   Status_H  : Adi.Widget.Label.Label_Handle;
   Back_H, Forward_H, Reload_H : Adi.Widget.Button.Button_Handle;
   Spinner_H : Adi.Widget.RLottie.RLottie_Handle;
   Find_Bar_H    : Adi.Widget.Widget_Handle;
   Find_Field_H  : Adi.Widget.Text_Input.Text_Input_Handle;
   Find_Result_H : Adi.Widget.Label.Label_Handle;
   Page_Menu : Adi.Widget.Context_Menu.Menu_Handle;
   --  Whether the Reload button shows Stop.
   Showing_Stop : Boolean := False;

   --  Every navigation is a new generation; what arrives for an older
   --  one is dropped.
   Generation : Natural := 0;

   --  The navigation in flight: the redirects and refreshes its chain
   --  followed before its request, whether a hop of that chain was
   --  public, and the text typed for it when that named no scheme.
   Chain_Hops   : Natural := 0;
   Chain_Public : Boolean := False;
   --  It is Back, Forward or Reload: to the place its entry was left at.
   Returning    : Boolean := False;
   Typed_Text   : Unbounded_String;

   Engine : Unbounded_String := To_Unbounded_String (Browser_URLs.Default_Search_Engine);

   --  Which trust anchors Set_Trust chose, for the start page.
   Trust_Description : Unbounded_String;

   History : Browser_History.History;

   function Position return Natural is (Browser_History.Position (History));

   --  Where the page that arrived last was to be shown: at its address's
   --  fragment when not Known.
   Arrival : Browser_History.Place;

   --  The offset the view is on its way to, while Placing: the page is
   --  not tall enough yet. Placed_At is how far it got: at another
   --  offset, the reader has scrolled, and is left there.
   Placing   : Boolean := False;
   Wanted    : Adi.Core.Pixel_Type := 0.0;
   Placed_At : Adi.Core.Pixel_Type := 0.0;

   --  The page shown: its address, the base of what it refers to, and
   --  its source, set again once its stylesheets are in.
   Current_URL : Unbounded_String;
   --  The page shown is on this machine or its network, so it may load
   --  from there.
   Page_Local  : Boolean := False;
   Source      : Unbounded_String;
   Loading     : Boolean := False;
   --  What the status line says of the page itself, ahead of how its
   --  resources are coming along; and whether it failed outright.
   Page_Note   : Unbounded_String;
   Page_Failed : Boolean := False;
   --  Stopped: the page asks for nothing more until the next navigation.
   Stopped     : Boolean := False;
   --  Images in since the last layout, and when that was.
   Relayout_Due  : Boolean := False;
   Last_Relayout : Ada.Real_Time.Time := Ada.Real_Time.Clock;

   Sheets         : Sheet_Maps.Map;
   Sheets_Waiting : String_Sets.Set;
   --  A navigation cancelled stylesheets the page shown waited for.
   Sheets_Cut     : Boolean := False;
   Images         : Image_Maps.Map;
   Images_Waiting : String_Sets.Set;
   Images_Failed  : String_Sets.Set;
   Requested      : Natural := 0;
   --  Bytes the page's resources brought, and the most those still on
   --  their way may bring: a request is charged its kind's limit until
   --  it is back.
   Page_Bytes     : Natural := 0;
   Reserved       : Natural := 0;
   --  The pixels the page's images decode to.
   Decoded_Pixels : Natural := 0;

   --  A message the reader is told, held a while before the page's
   --  progress takes the status line back; and that progress as last
   --  shown, so it is set only when it changes.
   Note_Until  : Ada.Real_Time.Time := Ada.Real_Time.Clock;
   Note_Hold   : constant Duration := 3.0;
   Last_Status : Unbounded_String;

   --  What the status line's icon says.
   type Status_Kind is (Neutral, Secure, Insecure, Failure);

   procedure Set_Status (Text : String; Kind : Status_Kind := Neutral) is
   begin
      Last_Status := To_Unbounded_String (Text);
      Adi.Widget.Label.Set_Text (Status_H, Text);
      Adi.Widget.Label.Set_Icon
        (Status_H,
         Adi.Assets.Get_Image
           (case Kind is
               when Neutral  => "icons.svg?id=info",
               when Secure   => "icons.svg?id=lock",
               when Insecure => "icons.svg?id=lock_open",
               when Failure  => "icons.svg?id=error"));
   end Set_Status;

   function Busy return Boolean is
     (Loading or else not Sheets_Waiting.Is_Empty or else not Images_Waiting.Is_Empty);

   procedure Update_Buttons is
   begin
      --  Reload is Stop while anything loads, and the spinner turns.
      if Busy /= Showing_Stop then
         Showing_Stop := Busy;
         Adi.Widget.Button.Set_Icon
           (Reload_H, Adi.Assets.Get_Image
                        (if Busy then "icons.svg?id=stop" else "icons.svg?id=reload"));
         Adi.Widget.Set_Visible (Adi.Widget.RLottie."+" (Spinner_H), Busy);
         if Busy then
            Adi.Widget.RLottie.Start (Spinner_H);
         else
            Adi.Widget.RLottie.Stop (Spinner_H);
         end if;
      end if;
      Adi.Widget.Set_Disabled
        (Adi.Widget.Button."+" (Back_H), not Browser_History.Can_Back (History));
      Adi.Widget.Set_Disabled
        (Adi.Widget.Button."+" (Forward_H), not Browser_History.Can_Forward (History));
      Adi.Widget.Set_Disabled (Adi.Widget.Button."+" (Reload_H), Position = 0 and then not Busy);
   end Update_Buttons;

   function Security_Note return String is
     (if Browser_URLs.Scheme_Of (To_String (Current_URL)) = "https" then ""
      else "  -  Not secure: this page came over plain http.");

   function Page_Kind return Status_Kind is
     (if Page_Failed then Failure
      elsif Browser_URLs.Scheme_Of (To_String (Current_URL)) = "https" then Secure
      else Insecure);

   --  Stylesheets and images still on their way, for the status line.
   function Progress return String is
     (if Sheets_Waiting.Is_Empty and then Images_Waiting.Is_Empty then "Done."
      else "Loading" & Natural'Image (Natural (Sheets_Waiting.Length + Images_Waiting.Length))
           & " more resources...");

   --  Tells the reader Text, and keeps it there a while.
   procedure Note (Text : String; Kind : Status_Kind) is
      use type Ada.Real_Time.Time;
   begin
      Set_Status (Text, Kind);
      Note_Until := Ada.Real_Time.Clock + Ada.Real_Time.To_Time_Span (Note_Hold);
   end Note;

   --  The page's state on the status line: not over a note still held,
   --  nor after Stop, and only when it changed.
   procedure Show_Progress is
      use type Ada.Real_Time.Time;
      Text : constant String :=
        (if Page_Failed then To_String (Page_Note)
         else To_String (Page_Note) & Progress & Security_Note);
   begin
      if not Loading and then not Stopped and then Position > 0
        and then Ada.Real_Time.Clock >= Note_Until
        and then Text /= To_String (Last_Status)
      then
         Set_Status (Text, Page_Kind);
      end if;
   end Show_Progress;

   --  Scrolls to what the address's fragment names, as written or else
   --  decoded; to the top without one. False when the page lacks it.
   function Show_Fragment return Boolean is
      Fragment : constant String := Browser_URLs.Fragment_Of (To_String (Current_URL));
   begin
      return Scroll_To_Id (View_H, Fragment)
        or else Scroll_To_Id (View_H, Browser_URLs.Decoded_Fragment (Fragment));
   end Show_Fragment;

   function Offset return Adi.Core.Pixel_Type is (Adi.Widget.Get_Scroll_Offset_Y (+View_H));

   --  Whether the view is still on its way to Wanted: a page that became
   --  shorter took it back to its end, else the reader scrolled.
   function Still_Placing return Boolean is
     (Placing
      and then Offset = Adi.Core.Pixel_Type'Min
                          (Placed_At, Adi.Widget.Get_Scroll_Max_Offset_Y (+View_H)));

   --  Goes to Wanted, or as near as the page reaches, for as long as it
   --  may still grow.
   procedure Approach is
   begin
      Adi.Widget.Set_Scroll_Offset_Y (+View_H, Wanted);
      Placed_At := Offset;
      Placing := Placed_At < Wanted and then (Busy or else Relayout_Due);
   end Approach;

   --  Shows the document set at To. Its fragment comes first in any case:
   --  that opens the details elements around it.
   procedure Go_To_Place (To : Browser_History.Place) is
      Ignored : Boolean := Show_Fragment;
   begin
      Placing := False;
      if To.Known then
         --  Laid out, it has a height and has asked for its images.
         Adi.Widget.Build_Items (+View_H);
         --  The view holds the fragment no more, and no fling runs.
         Ignored := Scroll_To_Id (View_H, "");
         Wanted := To.Offset;
         Approach;
      end if;
   end Go_To_Place;

   --  Sets Source again, for its stylesheets, and goes to To.
   procedure Display_Again (To : Browser_History.Place) is
   begin
      Adi.Widget.Label.Set_Text (Find_Result_H, "");
      Set_HTML (View_H, To_String (Source));
      Go_To_Place (To);
   end Display_Again;

   procedure Display (HTML : String) is
   begin
      Source := To_Unbounded_String (HTML);
      Display_Again (Arrival);
   end Display;

   --  Where the reader is, or is being taken.
   function Reader_Offset return Adi.Core.Pixel_Type is
     (if Still_Placing then Wanted else Offset);

   --  The place that keeps the reader where they are as the page is set
   --  again: its fragment, while the view is where that puts it.
   function Reader_Place return Browser_History.Place is
      At_Fragment : Boolean := False;
   begin
      if not Still_Placing and then Browser_URLs.Fragment_Of (To_String (Current_URL)) /= "" then
         Adi.Widget.Build_Items (+View_H);
         declare
            Before : constant Adi.Core.Pixel_Type := Offset;
         begin
            if Show_Fragment then
               Adi.Widget.Build_Items (+View_H);
               At_Fragment := Offset = Before;
               Adi.Widget.Set_Scroll_Offset_Y (+View_H, Before);
            end if;
         end;
      end if;
      return (if At_Fragment then (Known => False)
              else (Known => True, Offset => Reader_Offset));
   end Reader_Place;

   --  The page shown is about to be left, or read again. One that failed
   --  leaves its entry as it was.
   procedure Keep_Place is
   begin
      if not Page_Failed then
         Browser_History.Leave (History, Reader_Place);
      end if;
      Placing := False;
   end Keep_Place;

   ---------------------------------------------------------------------------
   --  What the view asks for while it parses and lays out a page.
   ---------------------------------------------------------------------------

   --  Whether the page shown will never get a resource of Kind at URL:
   --  stopped, past its counts or bytes, or into a private network from
   --  a public page.
   function Refused (Kind : Browser_Net.Request_Kind; URL : String) return Boolean is
     (Stopped
      or else not Browser_URLs.Is_Web (URL)
      --  A secure page loads nothing over plain http.
      or else Browser_URLs.Downgrades (To_String (Current_URL), URL)
      or else (not Page_Local and then Browser_URLs.Is_Private (URL))
      or else Requested >= Max_Stylesheets + Max_Images
      or else Page_Bytes + Browser_Net.Limit (Kind) > Max_Page_Bytes);

   --  Whether the page may ask for one more resource of Kind at URL now:
   --  not refused, not while it is being replaced, and within the bytes
   --  the requests on their way may still bring.
   function May_Request (Kind : Browser_Net.Request_Kind; URL : String) return Boolean is
     (not Loading
      and then not Refused (Kind, URL)
      and then Page_Bytes + Reserved + Browser_Net.Limit (Kind) <= Max_Page_Bytes);

   procedure Request (Kind : Browser_Net.Request_Kind; URL : String) is
   begin
      Requested := Requested + 1;
      Reserved := Reserved + Browser_Net.Limit (Kind);
      Browser_Net.Request
        (Kind, URL, Generation,
         Allow_Private => Page_Local);
   end Request;

   --  A request of Kind is back with Bytes.
   procedure Returned (Kind : Browser_Net.Request_Kind; Bytes : Natural) is
   begin
      Reserved := Reserved - Natural'Min (Reserved, Browser_Net.Limit (Kind));
      Page_Bytes := Page_Bytes + Bytes;
   end Returned;

   function Load_Resource (Self : Html_View_Handle; URI : String) return String is
      pragma Unreferenced (Self);
      URL : constant String := Browser_URLs.Resolve (To_String (Current_URL), URI);
   begin
      if Sheets.Contains (URL) then
         return Sheets.Element (URL);
      elsif not Sheets_Waiting.Contains (URL)
        and then Natural (Sheets.Length + Sheets_Waiting.Length) < Max_Stylesheets
        and then May_Request (Browser_Net.Stylesheet, URL)
      then
         Sheets_Waiting.Include (URL);
         Request (Browser_Net.Stylesheet, URL);
      end if;
      return "";
   end Load_Resource;

   function Load_Asset (Self : Html_View_Handle; URI : String) return Asset_Result is
      pragma Unreferenced (Self);
      URL : constant String := Browser_URLs.Resolve (To_String (Current_URL), URI);
   begin
      if Images.Contains (URL) then
         return (State => Available, Image => Adi.Image.To_Handle (Images.Element (URL)));
      elsif Images_Failed.Contains (URL) then
         --  It will not come: the view shows what stands for it.
         return (State => Failed);
      elsif not Images_Waiting.Contains (URL) then
         if Natural (Images.Length + Images_Waiting.Length + Images_Failed.Length) >= Max_Images
           or else Refused (Browser_Net.Image, URL)
         then
            --  Never to be asked for, so never coming.
            return (State => Failed);
         elsif May_Request (Browser_Net.Image, URL) then
            Images_Waiting.Include (URL);
            Request (Browser_Net.Image, URL);
         end if;
         --  Else not now: a navigation is under way, or the requests on
         --  their way hold the bytes; it is asked for again later.
      end if;
      return (State => Pending);
   end Load_Asset;

   procedure Link_Clicked (Self : Html_View_Handle; Href : String) is
      pragma Unreferenced (Self);
      URL : constant String := Browser_URLs.Resolve (To_String (Current_URL), Href);
   begin
      if not Browser_URLs.Is_Web (URL) then
         Note ("Blocked a link to " & Browser_URLs.Scheme_Of (URL)
               & ": only http and https addresses are opened.", Failure);
      else
         Go_To (URL);
      end if;
   end Link_Clicked;

   ---------------------------------------------------------------------------
   --  What the network brings back.
   ---------------------------------------------------------------------------

   function Decode_Image (R : Browser_Net.Result; Owner : out Adi.Image.Image_Owner) return Boolean is
      Media : constant String :=
        Browser_Pages.Media_Type_Of (To_String (R.Content_Type));
      Data  : constant String := To_String (R.Data);
   begin
      Owner := Adi.Image.Null_Image_Owner;
      if not R.OK or else R.Status not in 200 .. 299 or else Data'Length = 0 then
         return False;
      end if;
      --  Within what one image and the whole page may decode to.
      declare
         Pixels : constant Natural :=
           Browser_Pages.Image_Pixels (Data, Browser_Pages.Sniff_Image (Data, Media));
      begin
         if Pixels = 0 or else Pixels > Max_Page_Pixels - Decoded_Pixels then
            return False;
         end if;
         Decoded_Pixels := Decoded_Pixels + Pixels;
      end;
      case Browser_Pages.Sniff_Image (Data, Media) is
         when Browser_Pages.None =>
            return False;
         when Browser_Pages.SVG =>
            Owner := Adi.Image.Load_SVG_From_String (Browser_Pages.To_UTF8 (Data, ""));
         when Browser_Pages.Raster =>
            Owner := Adi.Image.Load_From_Memory
              (Data'Address, System.Storage_Elements.Storage_Count (Data'Length));
      end case;
      return Adi.Image.Is_Valid (Adi.Image.To_Handle (Owner));
   end Decode_Image;

   procedure Show_Page (R : Browser_Net.Result) is
      Media   : constant String := Browser_Pages.Media_Type_Of (To_String (R.Content_Type));
      Charset : constant String := Browser_Pages.Charset_Of (To_String (R.Content_Type));
      Final   : constant String := To_String (R.Final_URL);
      Old_Images : Image_Maps.Map;
   begin
      Current_URL := R.Final_URL;
      Page_Local := R.Local;
      Adi.Widget.Text_Input.Set_Text (Address_H, Final);

      --  The old page's images go once the view lets go of them.
      Image_Maps.Move (Old_Images, Images);
      Sheets.Clear;
      Sheets_Waiting.Clear;
      Sheets_Cut := False;
      Images_Waiting.Clear;
      Images_Failed.Clear;
      Requested := 0;
      Reserved := 0;
      Decoded_Pixels := 0;
      Page_Bytes := Length (R.Data);
      --  Before the page is shown: a page the view cannot display
      --  reports it as it is shown (Page_Broke).
      Page_Failed := False;
      Page_Note := To_Unbounded_String
        (if R.Status >= 400 then "HTTP" & Natural'Image (R.Status) & ".  " else "");

      case Browser_Pages.Form_Of (Media, To_String (R.Data)) is
         when Browser_Pages.Markup =>
            Display (Browser_Pages.To_UTF8 (To_String (R.Data), Charset));
         when Browser_Pages.Text =>
            --  JSON is UTF-8 (RFC 8259, 8.1).
            Display (Browser_Pages.Text_Page
                       (Browser_Pages.To_UTF8
                          (To_String (R.Data),
                           (if Ada.Strings.Fixed.Tail (Media, 4) = "json" then "" else Charset))));
         when Browser_Pages.Picture =>
            declare
               Owner : Adi.Image.Image_Owner;
            begin
               if Decode_Image (R, Owner) then
                  Images.Include (Final, Owner);
                  Display ("<p style='text-align: center'><img src=""" & Browser_Pages.Escape (Final)
                           & """></p>");
               else
                  Display (Browser_Pages.Message_Page
                             ("This image cannot be shown",
                              "It is not a PNG, JPEG, GIF or SVG image, or it is damaged."));
               end if;
            end;
         when Browser_Pages.Unknown =>
            Display (Browser_Pages.Message_Page
                       ("This page cannot be shown",
                        "The server sent " & (if Media = "" then "data of no known type" else Media)
                        & ", which this browser does not display."));
      end case;
      Old_Images.Clear;
   end Show_Page;

   procedure Navigate
     (URL       : String;
      New_Entry : Boolean;
      Target    : Natural;
      Typed     : String := "";
      Hops      : Natural := 0;
      Public    : Boolean := False);

   --  The page R just shown declares a refresh: followed in its place,
   --  offered in a bar at its top, or refused, as
   --  Browser_URLs.Follows_Refresh decides.
   procedure Follow_Refresh (R : Browser_Net.Result) is
      F : constant Adi.HTML_Refresh.Refresh := Get_Refresh (View_H);
   begin
      if not F.Present or else Length (F.URL) = 0 then
         return;
      end if;
      declare
         From   : constant String := To_String (Current_URL);
         To     : constant String := Browser_URLs.Resolve (From, To_String (F.URL));
         Used   : constant Natural :=
           Natural'Min (Browser_Net.Max_Redirects, Chain_Hops + R.Redirects);
         Public : Boolean := Chain_Public;
         Action : constant Browser_URLs.Refresh_Action :=
           Browser_URLs.Follows_Refresh
             (From, To, F.Seconds,
              Dialled_Public => not R.Local,
              Hops_Left      => Browser_Net.Max_Redirects - Used,
              Public_Origin  => Public);
         use all type Browser_URLs.Refresh_Action;
      begin
         case Action is
            when Ignore =>
               null;
            when Follow =>
               Navigate (To, New_Entry => False, Target => Position,
                         Hops => Used + 1, Public => Public);
            when Offer_Later | Offer_Insecure | Offer_Spent =>
               Display (Browser_Pages.With_Notice
                          (To_String (Source),
                           (case Action is
                               when Offer_Later => Browser_Pages.Refresh_Delay_Text (F.Seconds),
                               when Offer_Insecure =>
                                 "This page moves on to one over plain http.",
                               when others =>
                                 "This page moves on, past the redirects followed at once."),
                           "Continue to " & To, To));
            when Refuse_Scheme =>
               Append (Page_Note, "Blocked its refresh to " & Browser_URLs.Scheme_Of (To)
                                  & ": only http and https addresses are opened.  ");
            when Refuse_Private =>
               Append (Page_Note, "Blocked its refresh to an address on this machine "
                                  & "or its network.  ");
         end case;
      end;
   end Follow_Refresh;

   --  The view could not display the page shown and shows its failure
   --  document (Browser_Pages.Failure_Page) instead; run from
   --  Adi.Dispatch the frame after. The status line says so, and what the
   --  page still waits for is cancelled, unless another page is on its
   --  way.
   procedure Page_Broke (Self : Html_View_Handle; Failure : Failure_Report) is
      pragma Unreferenced (Self);
   begin
      Page_Failed := True;
      Placing := False;
      Page_Note := To_Unbounded_String
        ("Failed: " & Browser_Pages.Failure_Title & " (" & To_String (Failure.Name) & ").");
      if not Loading then
         Generation := Generation + 1;
         Browser_Net.Cancel_Before (Generation);
         Sheets_Waiting.Clear;
         Images_Waiting.Clear;
         Relayout_Due := False;
      end if;
   end Page_Broke;

   --  A result that raised while it was taken: the page it is for is
   --  replaced by the failure page, as one the view could not display.
   procedure Result_Failed (E : Ada.Exceptions.Exception_Occurrence) is
   begin
      Adi.Log.Error ("Browser_Session: " & Ada.Exceptions.Exception_Information (E));
      Loading := False;
      Arrival := (Known => False);
      Display (Browser_Pages.Failure_Page);
      Page_Failed := True;
      Page_Note := To_Unbounded_String
        ("Failed: " & Browser_Pages.Failure_Title & " ("
         & Ada.Exceptions.Exception_Name (E) & ").");
      Generation := Generation + 1;
      Browser_Net.Cancel_Before (Generation);
      Sheets_Waiting.Clear;
      Images_Waiting.Clear;
   end Result_Failed;

   --  Runs on the main thread when results are waiting.
   procedure Take_Results is
      R : Browser_Net.Result;
      Images_Arrived : Boolean := False;
      Sheets_Arrived : Boolean := False;
   begin
      while Browser_Net.Take (R) loop
         if R.Generation = Generation then
            begin
               case R.Kind is
                  when Browser_Net.Page =>
                     Keep_Place;
                     Loading := False;
                     Browser_History.Arrived
                       (History, To_String (if R.OK then R.Final_URL else R.URL));
                     Arrival := (if R.OK and then Returning and then R.Redirects = 0
                                 then Browser_History.Place_At (History, Position)
                                 else (Known => False));
                     if R.OK then
                        Show_Page (R);
                        Follow_Refresh (R);
                     else
                        --  The page that failed is the one shown now, with
                        --  its reason; a name typed without a scheme that
                        --  does not resolve, with a search for the text.
                        Current_URL := R.URL;
                        Page_Local := False;
                        declare
                           Search : constant String :=
                             (if Browser_URLs.Offers_Search
                                   (To_String (Typed_Text), R.Name_Unknown, Chain_Hops + R.Redirects)
                              then Browser_URLs.Search_URL (To_String (Engine), To_String (Typed_Text))
                              else "");
                        begin
                           Display (Browser_Pages.Message_Page
                                      ("This page cannot be opened", To_String (R.Error),
                                       Link_Text => (if Search = "" then ""
                                                     else "Search for " & To_String (Typed_Text)),
                                       Link_URL  => Search));
                        end;
                        Page_Failed := True;
                        Page_Note := To_Unbounded_String ("Failed: " & To_String (R.Error));
                     end if;

                  when Browser_Net.Stylesheet =>
                     Sheets_Waiting.Exclude (To_String (R.URL));
                     Returned (R.Kind, Length (R.Data));
                     if R.OK and then R.Status in 200 .. 299
                       and then Browser_Pages.Media_Type_Of (To_String (R.Content_Type))
                                in "text/css" | ""
                     then
                        Sheets.Include
                          (To_String (R.URL),
                           Browser_Pages.To_UTF8
                             (To_String (R.Data),
                              Browser_Pages.Charset_Of (To_String (R.Content_Type))));
                     else
                        --  Asked for no more: an empty sheet answers it.
                        Sheets.Include (To_String (R.URL), "");
                     end if;
                     Sheets_Arrived := True;

                  when Browser_Net.Image =>
                     Images_Waiting.Exclude (To_String (R.URL));
                     Returned (R.Kind, Length (R.Data));
                     declare
                        Owner : Adi.Image.Image_Owner;
                     begin
                        if Decode_Image (R, Owner) then
                           Images.Include (To_String (R.URL), Owner);
                           Images_Arrived := True;
                        else
                           Images_Failed.Include (To_String (R.URL));
                           --  Laid out again, its images ask once more
                           --  and answer that they failed (Load_Asset).
                           Images_Arrived := True;
                        end if;
                     end;
               end case;
            exception
               when E : others =>
                  Result_Failed (E);
            end;
         end if;
      end loop;

      --  The page parsed before its sheets were in: once the last one
      --  is, parse it again with them. Its images are kept, and the
      --  reader's place.
      if Sheets_Arrived and then Sheets_Waiting.Is_Empty then
         Relayout_Due := False;
         Display_Again (Reader_Place);
      elsif Images_Arrived then
         Relayout_Due := True;
         Tick (Adi.Window.Null_Window_Handle);
      end if;

      Show_Progress;
      Update_Buttons;
   end Take_Results;

   procedure Tick (W : Adi.Window.Window_Handle) is
      pragma Unreferenced (W);
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;
      Now : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
   begin
      Placing := Still_Placing;
      if Relayout_Due
        and then (Images_Waiting.Is_Empty
                  or else Now - Last_Relayout
                          >= Ada.Real_Time.To_Time_Span
                               (Duration'Max
                                  (Relayout_Interval,
                                   3.0 * Adi.Widget.Html_View.Statistics (View_H).Layout_Time)))
      then
         Assets_Changed (View_H);
         Relayout_Due := False;
         Last_Relayout := Now;
         if Placing then
            Adi.Widget.Build_Items (+View_H);
            Approach;
         end if;
      end if;

      --  Images a layout asked for start the spinner and Stop, and the
      --  status line catches up once a held note has had its time.
      if Busy /= Showing_Stop then
         Update_Buttons;
      end if;
      Show_Progress;
   end Tick;

   ---------------------------------------------------------------------------
   --  Navigation.
   ---------------------------------------------------------------------------

   --  Goes to URL, the page shown at another place in it, fetching
   --  nothing: to a new entry, unless URL is the address shown, or back to
   --  the entry Target. A page on its way is stopped, and the one shown
   --  asks again for what it still lacks: its images as it is laid out,
   --  its stylesheets as it is parsed.
   procedure Go_Within_Page (URL : String; New_Entry : Boolean; Target : Natural) is
      Parse_Again : constant Boolean := Loading and then Sheets_Cut;
      To          : constant Browser_History.Place :=
        (if New_Entry then (Known => False) else Browser_History.Place_At (History, Target));
   begin
      Keep_Place;
      if Loading then
         Sheets_Cut := False;
         Stop;
         Stopped := False;
         Reserved := 0;
      end if;
      if not New_Entry then
         Browser_History.Start_Return (History, Target);
      elsif URL /= To_String (Current_URL) then
         Browser_History.Start_New (History);
      end if;
      Browser_History.Arrived (History, URL);
      Current_URL := To_Unbounded_String (URL);
      Adi.Widget.Text_Input.Set_Text (Address_H, URL);
      if Parse_Again then
         Display_Again (To);
      else
         Go_To_Place (To);
      end if;
      Update_Buttons;
   end Go_Within_Page;

   --  A navigation to URL: a new entry after the current one, or a
   --  return to the entry Target; within the page shown when only the
   --  fragment differs. Typed is the text it was read from
   --  when that named no scheme. Hops redirects and refreshes led to
   --  it, Public says whether one of them was public: a refresh's.
   procedure Navigate
     (URL       : String;
      New_Entry : Boolean;
      Target    : Natural;
      Typed     : String := "";
      Hops      : Natural := 0;
      Public    : Boolean := False) is
   begin
      if not Browser_URLs.Is_Web (URL) then
         Note ("Only http and https addresses are opened.", Failure);
         return;
      end if;
      --  Reload, and a page that failed, are fetched all the same.
      if not Page_Failed
        and then (if New_Entry then Browser_URLs.Is_Within_Page (To_String (Current_URL), URL)
                  else Target /= Position
                       and then Browser_URLs.Without_Fragment (URL)
                                = Browser_URLs.Without_Fragment (To_String (Current_URL)))
      then
         Go_Within_Page (URL, New_Entry, Target);
         return;
      end if;
      Chain_Hops := Hops;
      Chain_Public := Public;
      Returning := not New_Entry and then Hops = 0;
      Typed_Text := To_Unbounded_String (Typed);

      Generation := Generation + 1;
      Browser_Net.Cancel_Before (Generation);
      Loading := True;
      Stopped := False;
      if New_Entry then
         Browser_History.Start_New (History);
      else
         Browser_History.Start_Return (History, Target);
      end if;

      --  What the old page still waits for will not come.
      Sheets_Cut := Sheets_Cut or else not Sheets_Waiting.Is_Empty;
      Sheets_Waiting.Clear;
      Images_Waiting.Clear;

      Adi.Widget.Text_Input.Set_Text (Address_H, URL);
      Set_Status ("Loading " & URL & " ...");
      Browser_Net.Request
        (Browser_Net.Page, URL, Generation,
         --  Going somewhere is the reader's choice, wherever it leads;
         --  a refresh after a public hop is not.
         Allow_Private => not Public,
         Max_Hops      => Browser_Net.Max_Redirects - Hops);
      Update_Buttons;
   end Navigate;

   procedure Go_To (URL : String) is
   begin
      Navigate (URL, New_Entry => True, Target => 0);
   end Go_To;

   procedure Go_To_Input (Text : String) is
      I : constant Browser_URLs.Input := Browser_URLs.Classify (Text);
   begin
      case I.Kind is
         when Browser_URLs.Navigate =>
            Navigate (To_String (I.Text), New_Entry => True, Target => 0,
                      Typed => (if I.Explicit then ""
                                else Ada.Strings.Fixed.Trim (Text, Ada.Strings.Both)));
         when Browser_URLs.Search =>
            declare
               URL : constant String :=
                 Browser_URLs.Search_URL (To_String (Engine), To_String (I.Text));
            begin
               if URL = "" then
                  Note ("That is too long to search for.", Failure);
               else
                  Go_To (URL);
               end if;
            end;
         when Browser_URLs.Refuse =>
            Note ((if I.Credentials
                   then "That looks like a user name and password: it is neither opened "
                        & "nor searched for."
                   elsif Length (I.Text) = 0 then "That is not an address."
                   else "Only http and https addresses are opened, not "
                        & To_String (I.Text) & ":."),
                  Failure);
      end case;
   end Go_To_Input;

   procedure Go_To_Typed is
   begin
      Go_To_Input (Adi.Widget.Text_Input.Get_Text (Address_H));
   end Go_To_Typed;

   procedure Set_Search_Engine (Template : String) is
   begin
      Engine := To_Unbounded_String (Template);
   end Set_Search_Engine;

   function Search_Engine return String is (To_String (Engine));

   procedure Set_Trust (Trust : Browser_Trust.Choice) is
   begin
      Browser_Net.Set_Trust (Trust);
      Trust_Description := Trust.Description;
   end Set_Trust;

   procedure Back is
   begin
      if Browser_History.Can_Back (History) then
         declare
            T : constant Positive := Browser_History.Base (History) - 1;
         begin
            Navigate (Browser_History.Entry_At (History, T), New_Entry => False, Target => T);
         end;
      end if;
   end Back;

   procedure Forward is
   begin
      if Browser_History.Can_Forward (History) then
         declare
            T : constant Positive := Browser_History.Base (History) + 1;
         begin
            Navigate (Browser_History.Entry_At (History, T), New_Entry => False, Target => T);
         end;
      end if;
   end Forward;

   procedure Reload is
   begin
      if Position > 0 then
         Navigate (Browser_History.Entry_At (History, Position), New_Entry => False,
                   Target => Position);
      end if;
   end Reload;

   procedure Stop is
      --  Some stylesheets came, and the page waits for the rest to be
      --  parsed with them.
      Parse_Again : constant Boolean :=
        not Sheets.Is_Empty and then (Sheets_Cut or else not Sheets_Waiting.Is_Empty);
   begin
      if not Busy then
         return;
      end if;
      Generation := Generation + 1;
      Browser_Net.Cancel_Before (Generation);
      Sheets_Waiting.Clear;
      Images_Waiting.Clear;
      Stopped := True;

      --  The page asked for never came: the history never took it, and
      --  the address bar goes back to the page shown.
      Browser_History.Cancel (History);
      if Loading then
         Loading := False;
         Adi.Widget.Text_Input.Set_Text (Address_H, To_String (Current_URL));
      end if;

      Set_Status ("Stopped.", (if Position = 0 then Neutral else Page_Kind));
      Update_Buttons;

      if Parse_Again then
         Display_Again (Reader_Place);
      end if;
      --  What the page shown waited for will not come: laid out again,
      --  its images answer so (Load_Asset).
      Relayout_Due := True;
      Tick (Adi.Window.Null_Window_Handle);
   end Stop;

   procedure Show_Start is
   begin
      Display
        ("<div style='margin: 40px auto; max-width: 620px'>"
         & "<h1>Adi Browser</h1>"
         & "<p>A small browser: Adi's HTML view over the AHT client. Type an address, "
         & "or words to search for, above and press <b>Go</b>.</p>"
         & "<p>It opens http and https pages, with their stylesheets and their PNG, "
         & "JPEG, GIF and SVG images. It runs no scripts, sends no cookies, verifies "
         & "every certificate, and caps what a page may bring.</p>"
         & "<p>Try <a href='https://www.wikipedia.org/'>wikipedia.org</a>.</p></div>");
      Set_Status ("Ready.  " & To_String (Trust_Description));
   end Show_Start;

   procedure On_Back (W : Adi.Widget.Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Back;
   end On_Back;

   procedure On_Forward (W : Adi.Widget.Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Forward;
   end On_Forward;

   procedure On_Reload (W : Adi.Widget.Widget_Handle) is
      pragma Unreferenced (W);
   begin
      if Busy then
         Stop;
      else
         Reload;
      end if;
   end On_Reload;

   procedure On_Go (W : Adi.Widget.Widget_Handle) is
      pragma Unreferenced (W);
   begin
      Go_To_Typed;
   end On_Go;

   ---------------------------------------------------------------------------
   --  Find in page.
   ---------------------------------------------------------------------------

   procedure Find_Typed (Step : Find_Step) is
      Text : constant String := Adi.Widget.Text_Input.Get_Text (Find_Field_H);
   begin
      Adi.Widget.Label.Set_Text
        (Find_Result_H,
         (if Find (View_H, Text, Step) or else Text = "" then "" else "No matches"));
   end Find_Typed;

   procedure On_Find_Changed (W : Adi.Widget.Widget_Handle; Text : String) is
      pragma Unreferenced (W, Text);
   begin
      Find_Typed (Find_Here);
   end On_Find_Changed;

   procedure On_Key
     (Scancode : Adi.SDL.Events.SDL_Scancode;
      Keycode  : Adi.SDL.Events.SDL_Keycode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean;
      Handled  : in out Boolean)
   is
      pragma Unreferenced (Repeat);
      use Adi.SDL.Events;
      use type Adi.Widget.Widget_Handle;
      Win   : constant Adi.Window.Window_Handle := Adi.Window.Find_Host_Window (+View_H);
      Field : constant Adi.Widget.Widget_Handle := Adi.Widget.Text_Input."+" (Find_Field_H);
   begin
      --  A menu takes its own keys.
      if Handled or else Adi.Window.Overlay_Count (Win) > 0 then
         return;
      elsif Keycode = Character'Pos ('f') and then (Key_Mod and SDL_KMOD_CTRL) /= 0
        and then (Key_Mod and (SDL_KMOD_ALT or SDL_KMOD_GUI or SDL_KMOD_SHIFT)) = 0
      then
         Adi.Widget.Set_Visible (Find_Bar_H, True);
         Adi.Window.Set_Focus (Win, Field);
         --  What was looked for last is there to be typed over.
         Adi.Widget.On_Key_Down (Field, SDL_SCANCODE_A, SDL_KMOD_CTRL, Repeat => False);
      elsif not Adi.Widget.Is_Visible (Find_Bar_H) then
         return;
      elsif Scancode = SDL_SCANCODE_ESCAPE then
         Adi.Widget.Set_Visible (Find_Bar_H, False);
         Adi.Window.Set_Focus (Win, +View_H);
      elsif Scancode in SDL_SCANCODE_RETURN | SDL_SCANCODE_KP_ENTER
        and then Adi.Window.Get_Focus_Handle (Win) = Field
      then
         Find_Typed (if (Key_Mod and SDL_KMOD_SHIFT) /= 0 then Find_Previous else Find_Next);
      else
         return;
      end if;
      Handled := True;
   end On_Key;

   ---------------------------------------------------------------------------
   --  The page's context menu.
   ---------------------------------------------------------------------------

   type Menu_Command is
     (Open_Link, Copy_Link, Copy_Selection,
      Go_Back, Go_Forward, Reload_Page, Stop_Loading, Select_Page);

   --  The address of the link the menu was opened on and the text then
   --  selected, "" for none: the page may be another when an entry is
   --  chosen.
   Menu_Link      : Unbounded_String;
   Menu_Selection : Unbounded_String;

   function Title (C : Menu_Command) return String is
     (case C is
         when Open_Link      => "Open link",
         when Copy_Link      => "Copy link address",
         when Copy_Selection => "Copy",
         when Go_Back        => "Back",
         when Go_Forward     => "Forward",
         when Reload_Page    => "Reload",
         when Stop_Loading   => "Stop",
         when Select_Page    => "Select all");

   function Is_Offered (C : Menu_Command) return Boolean is
     (case C is
         when Open_Link | Copy_Link => Length (Menu_Link) > 0,
         when Copy_Selection        => Length (Menu_Selection) > 0,
         when Reload_Page           => not Busy,
         when Stop_Loading          => Busy,
         when others                => True);

   --  Whether C, offered, would do something.
   function Is_Enabled (C : Menu_Command) return Boolean is
     (case C is
         when Go_Back     => Browser_History.Can_Back (History),
         when Go_Forward  => Browser_History.Can_Forward (History),
         when Reload_Page => Position > 0,
         when Select_Page => Is_Selectable (View_H),
         when others      => True);

   procedure Show_Page_Menu (W : Adi.Widget.Widget_Handle; X, Y : Adi.Core.Pixel_Type) is
      use Adi.Widget.Context_Menu;
      --  What the view's scrolled parents move it by: the point is the
      --  window's.
      Shift : constant Adi.Core.Rectangle := Adi.Window.To_Window_Space (W, (others => 0.0));
      Href  : constant String := Link_At (View_H, X - Shift.X, Y - Shift.Y);
      Count : Natural := 0;
   begin
      Menu_Link := To_Unbounded_String
        (if Href = "" then "" else Browser_URLs.Resolve (To_String (Current_URL), Href));
      Menu_Selection := To_Unbounded_String (Selected_Text (View_H));
      Attach_Window (Page_Menu, Adi.Window.Find_Host_Window (W));
      Clear_Items (Page_Menu);
      for C in Menu_Command when Is_Offered (C) loop
         Add_Item (Page_Menu, Title (C));
         Count := Count + 1;
         Set_Item_Disabled (Page_Menu, Count, not Is_Enabled (C));
      end loop;
      Show_At (Page_Menu, X, Y);
   end Show_Page_Menu;

   procedure Copy (Text : String) is
   begin
      if not Adi.OS.Set_Clipboard_Text (Text) then
         Note ("The text could not be copied.", Failure);
      end if;
   end Copy;

   procedure Page_Menu_Chosen
     (Menu  : Adi.Widget.Context_Menu.Menu_Handle;
      Index : Positive;
      Text  : String)
   is
      pragma Unreferenced (Menu, Index);
   begin
      for C in Menu_Command when Title (C) = Text loop
         case C is
            when Open_Link      => Link_Clicked (View_H, To_String (Menu_Link));
            when Copy_Link      => Copy (To_String (Menu_Link));
            when Copy_Selection => Copy (To_String (Menu_Selection));
            when Go_Back        => Back;
            when Go_Forward     => Forward;
            when Reload_Page    => Reload;
            when Stop_Loading   => Stop;
            when Select_Page    =>
               Select_All (View_H);
               --  Ctrl+C is to copy it, wherever the focus was.
               Adi.Window.Set_Focus (Adi.Window.Find_Host_Window (+View_H), +View_H);
         end case;
      end loop;
   end Page_Menu_Chosen;

   procedure Attach
     (View    : Html_View_Handle;
      Address : Adi.Widget.Text_Input.Text_Input_Handle;
      Status  : Adi.Widget.Label.Label_Handle;
      Back, Forward, Reload : Adi.Widget.Button.Button_Handle;
      Spinner : Adi.Widget.RLottie.RLottie_Handle;
      Find_Bar    : Adi.Widget.Widget_Handle;
      Find_Field  : Adi.Widget.Text_Input.Text_Input_Handle;
      Find_Result : Adi.Widget.Label.Label_Handle;
      Default_CSS : String) is
   begin
      Spinner_H := Spinner;
      Adi.Widget.Set_Visible (Adi.Widget.RLottie."+" (Spinner_H), False);
      View_H := View;
      Address_H := Address;
      Status_H := Status;
      Back_H := Back;
      Forward_H := Forward;
      Reload_H := Reload;
      Find_Bar_H := Find_Bar;
      Find_Field_H := Find_Field;
      Find_Result_H := Find_Result;
      Adi.Widget.Set_Visible (Find_Bar_H, False);

      Set_Default_Stylesheet_String (View_H, Default_CSS);
      --  A page that fails is dropped and this shown in its place.
      Set_Failure_Policy (View_H, Contain);
      Set_Failure_HTML (View_H, Browser_Pages.Failure_Page);
      Connect_Failure (View_H, Page_Broke'Access);
      --  Pages render in the mode their doctype gives, as in a browser.
      Set_Quirks_Detection (View_H, True);
      Set_On_Load_Asset_Result (View_H, Load_Asset'Access);
      Set_On_Load_Resource (View_H, Load_Resource'Access);
      Connect_Link_Click (View_H, Link_Clicked'Access);
      Page_Menu := Adi.Widget.Context_Menu.Create_Handle;
      Adi.Widget.Context_Menu.Connect_Item_Selected (Page_Menu, Page_Menu_Chosen'Access);
      Adi.Widget.Connect_Context_Menu (+View_H, Show_Page_Menu'Access);
      Browser_Net.Start (Take_Results'Access);
      Update_Buttons;
   end Attach;

end Browser_Session;
