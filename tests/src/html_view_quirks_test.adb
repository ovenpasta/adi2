pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Adi.Core;
with Adi.CSS_Styles;  use Adi.CSS_Styles;
with Adi.Widget;
with Adi.Widget.Html_View;
with Adi.Widget.Html_View.Testing;
with Test_Support; use Test_Support;

--  The document mode a doctype gives, and the quirks it brings.
procedure Html_View_Quirks_Test is

   package HV renames Adi.Widget.Html_View;
   package T renames Adi.Widget.Html_View.Testing;

   function "+" (H : HV.Html_View_Handle) return Adi.Widget.Widget_Handle renames HV."+";

   use type Adi.Core.Pixel_Type;
   use type Adi.Widget.Item_Kind;
   use type HV.Document_Mode;

   W : constant HV.Html_View_Handle := HV.Create_Handle;

   procedure Lay_Out (HTML : String) is
   begin
      HV.Set_HTML (W, HTML);
      Adi.Widget.Set_Geometry (+W, (X => 0.0, Y => 0.0, Width => 640.0, Height => 600.0));
      Adi.Widget.Build_Items (+W);
   end Lay_Out;

   function Mode_Of (HTML : String) return HV.Document_Mode is
   begin
      HV.Set_HTML (W, HTML);
      return HV.Get_Document_Mode (W);
   end Mode_Of;

   procedure Expect (HTML : String; Mode : HV.Document_Mode; What : String) is
      Got : constant HV.Document_Mode := Mode_Of (HTML);
   begin
      Assert (Got = Mode, What & ": " & HV.Document_Mode'Image (Mode)
              & ", got " & HV.Document_Mode'Image (Got));
   end Expect;

   --  The text item reading Needle, or 0.
   function Text_Item (Needle : String) return Natural is
   begin
      for I in 1 .. Adi.Widget.Item_Count (+W) loop
         declare
            It : constant Adi.Widget.Item := Adi.Widget.Get_Item (+W, I);
         begin
            if It.Kind = Adi.Widget.Text_Item and then To_String (It.Text_Content) = Needle then
               return I;
            end if;
         end;
      end loop;
      return 0;
   end Text_Item;

   function Left_Of (Needle : String) return Adi.Core.Pixel_Type is
     (if Text_Item (Needle) = 0 then -1.0
      else Adi.Widget.Get_Item (+W, Text_Item (Needle)).Geometry.X);

   function Height_Of (Needle : String) return Adi.Core.Pixel_Type is
     (if Text_Item (Needle) = 0 then -1.0
      else T.Line_Item (W, Text_Item (Needle)).Geometry.Height);

   function Rules (Id : String) return Style_Rules is
      Found : Boolean;
      R     : constant Style_Rules := T.Element_Rules (W, Id, Found);
   begin
      Assert (Found, "element #" & Id & " has a cascade");
      return R;
   end Rules;

   HTML4_Transitional : constant String :=
     "<!DOCTYPE HTML PUBLIC ""-//W3C//DTD HTML 4.01 Transitional//EN""";
   XHTML_Transitional : constant String :=
     "<!DOCTYPE html PUBLIC ""-//W3C//DTD XHTML 1.0 Transitional//EN""";

   procedure Test_Detection is
      BOM : constant String :=
        [Character'Val (16#EF#), Character'Val (16#BB#), Character'Val (16#BF#)];
   begin
      Section ("mode detection");
      HV.Set_Quirks_Detection (W, True);
      Expect ("", HV.No_Quirks, "an empty source is no document");
      Expect ("<p>Hello</p>", HV.Quirks, "no doctype");
      Expect ("<html><body>x</body></html>", HV.Quirks, "html without a doctype");
      Expect ("<!DOCTYPE html><p>x", HV.No_Quirks, "<!DOCTYPE html>");
      Expect ("<!doctype HTML><p>x", HV.No_Quirks, "doctype in any case");
      Expect ("<!DoCtYpE hTmL >", HV.No_Quirks, "mixed case, space before >");
      Expect ("<!DOCTYPEhtml>", HV.No_Quirks, "no space before the name");
      Expect ("  " & ASCII.LF & ASCII.HT & "<!DOCTYPE html>", HV.No_Quirks,
              "whitespace before the doctype");
      Expect ("<!-- a comment --> <!-- another --><!DOCTYPE html>", HV.No_Quirks,
              "comments before the doctype");
      Expect ("<!--><!---><!DOCTYPE html>", HV.No_Quirks, "empty comments before it");
      Expect ("<?xml version=""1.0""?>" & ASCII.LF & "<!DOCTYPE html>", HV.No_Quirks,
              "an XML declaration before it");
      Expect (BOM & "<!DOCTYPE html>", HV.No_Quirks, "a byte order mark before it");
      Expect ("<p>x</p><!DOCTYPE html>", HV.Quirks, "a doctype after content");
      Expect ("text <!DOCTYPE html>", HV.Quirks, "a doctype after text");
      Expect ("<!-- unclosed <!DOCTYPE html>", HV.Quirks, "inside an unclosed comment");
      Expect ("<!DOCTYPE html SYSTEM ""about:legacy-compat"">", HV.No_Quirks,
              "about:legacy-compat");

      Expect ("<!DOCTYPE>", HV.Quirks, "no name");
      Expect ("<!DOCTYPE", HV.Quirks, "cut short");
      Expect ("<!DOCTYPE html", HV.Quirks, "no >");
      Expect ("<!DOCTYPE svg>", HV.Quirks, "a name other than html");
      Expect ("<!DOCTYPE html PUBLIC>", HV.Quirks, "PUBLIC without an id");
      Expect ("<!DOCTYPE html PUBLIC ""-//W3C//DTD HTML 4.01//EN>", HV.Quirks,
              "an id cut by >");
      Expect ("<!DOCTYPE html junk>", HV.Quirks, "junk after the name");
      Expect ("<!DOCTYPE html PUBLIC ""-//W3C//DTD HTML 4.01//EN"" junk>", HV.Quirks,
              "junk after the public id");
      Expect ("<!DOCTYPE html PUBLIC ""-//W3C//DTD HTML 4.01//EN"" ""x"" junk>",
              HV.No_Quirks, "junk after the system id is ignored");

      Expect ("<!DOCTYPE HTML PUBLIC ""-//W3C//DTD HTML 4.01//EN"" "
              & """http://www.w3.org/TR/html4/strict.dtd"">", HV.No_Quirks,
              "HTML 4.01 strict");
      Expect ("<!DOCTYPE HTML PUBLIC ""-//W3C//DTD HTML 3.2 Final//EN"">", HV.Quirks,
              "HTML 3.2");
      Expect ("<!doctype html public ""-//w3c//dtd html 3.2 final//en"">", HV.Quirks,
              "HTML 3.2 in lower case");
      Expect ("<!DOCTYPE html PUBLIC ""-//IETF//DTD HTML//EN"">", HV.Quirks, "IETF HTML");
      Expect ("<!DOCTYPE html PUBLIC ""HTML"">", HV.Quirks, "public id HTML");
      Expect ("<!DOCTYPE html PUBLIC ""-/W3C/DTD HTML 4.0 Transitional/EN"">", HV.Quirks,
              "the malformed 4.0 transitional id");
      Expect ("<!DOCTYPE html SYSTEM "
              & """http://www.ibm.com/data/dtd/v11/ibmxhtml1-transitional.dtd"">",
              HV.Quirks, "the IBM system id");
      Expect (HTML4_Transitional & ">", HV.Quirks,
              "HTML 4.01 transitional without a system id");
      Expect (HTML4_Transitional & " ""http://www.w3.org/TR/html4/loose.dtd"">",
              HV.Limited_Quirks, "HTML 4.01 transitional with a system id");
      Expect ("<!DOCTYPE HTML PUBLIC ""-//W3C//DTD HTML 4.01 Frameset//EN"" "
              & """http://www.w3.org/TR/html4/frameset.dtd"">", HV.Limited_Quirks,
              "HTML 4.01 frameset with a system id");
      Expect (XHTML_Transitional & ">", HV.Limited_Quirks,
              "XHTML 1.0 transitional without a system id");
      Expect (XHTML_Transitional
              & " ""http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd"">",
              HV.Limited_Quirks, "XHTML 1.0 transitional");
      Expect ("<!DOCTYPE html PUBLIC ""-//W3C//DTD XHTML 1.0 Strict//EN"" "
              & """http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd"">", HV.No_Quirks,
              "XHTML 1.0 strict");
      Expect ("<!DOCTYPE html PUBLIC '-//W3C//DTD XHTML 1.1//EN' "
              & "'http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd'>", HV.No_Quirks,
              "single quotes");

      HV.Set_HTML (W, "<p>x");
      HV.Clear (W);
      Assert (HV.Get_Document_Mode (W) = HV.No_Quirks, "Clear leaves no document: no quirks");
   end Test_Detection;

   --  Off at first: every document is in standards mode until the view
   --  is told to read the doctype, which parses the document again.
   procedure Test_Setting is
      V : constant HV.Html_View_Handle := HV.Create_Handle;
   begin
      Section ("detection setting");
      Assert (not HV.Get_Quirks_Detection (V), "detection is off at first");
      HV.Set_HTML (V, "<p>no doctype</p>");
      Assert (HV.Get_Document_Mode (V) = HV.No_Quirks, "off: no doctype is standards");
      HV.Set_HTML (V, HTML4_Transitional & ">");
      Assert (HV.Get_Document_Mode (V) = HV.No_Quirks, "off: a legacy doctype is standards");
      HV.Set_Quirks_Detection (V, True);
      Assert (HV.Get_Quirks_Detection (V), "detection is on");
      Assert (HV.Get_Document_Mode (V) = HV.Quirks, "turning it on reads the document again");
      HV.Set_Quirks_Detection (V, False);
      Assert (HV.Get_Document_Mode (V) = HV.No_Quirks, "turning it off again");
      declare
         Handle : Adi.Widget.Widget_Handle := +V;
      begin
         Adi.Widget.Destroy (Handle);
      end;
   end Test_Setting;

   --  A table under a centred, large, bold, tall-lined ancestor.
   function Table_Page (Doctype : String; Extra_CSS : String := "") return String is
     (Doctype
      & "<style>body { font-size: 16px; line-height: 1.5 }"
      & " .outer { text-align: center; font-size: 30px; font-weight: 700;"
      & " font-style: italic; line-height: 3; white-space: nowrap }"
      & Extra_CSS & "</style>"
      & "<div class=""outer""><p>Above</p>"
      & "<table id=""t"" style=""width: 100%""><tr><td id=""c"">Cell</td></tr></table></div>");

   procedure Test_Table_Quirk is
   begin
      Section ("table quirk");
      HV.Set_Quirks_Detection (W, False);
      Lay_Out (Table_Page (""));
      Assert (HV.Get_Document_Mode (W) = HV.No_Quirks, "without detection, standards");
      Assert (not Opt_Text_Align.Is_Set (Rules ("t").Text_Align),
              "without detection: the table inherits");
      Assert (Left_Of ("Cell") > 200.0, "without detection: the cell's text is centred");

      HV.Set_Quirks_Detection (W, True);
      Lay_Out (Table_Page (""));
      Assert (HV.Get_Document_Mode (W) = HV.Quirks, "the page is in quirks mode");
      declare
         R : constant Style_Rules := Rules ("t");
      begin
         Assert (Opt_Text_Align.Is_Set (R.Text_Align) and then R.Text_Align.Value = Text_Start,
                 "quirks: the table's text-align is start");
         Assert (Opt_Font_Size.Is_Set (R.Font_Size) and then R.Font_Size.Value = Px (16),
                 "quirks: the table's font-size is medium");
         Assert (Opt_Font_Weight.Is_Set (R.Font_Weight)
                 and then R.Font_Weight.Value = Default_Font_Weight,
                 "quirks: the table's font-weight is normal");
         Assert (Opt_Font_Style.Is_Set (R.Font_Style)
                 and then R.Font_Style.Value = Default_Font_Style,
                 "quirks: the table's font-style is normal");
         Assert (Opt_Line_Height.Is_Set (R.Line_Height)
                 and then R.Line_Height.Value = Default_Line_Height,
                 "quirks: the table's line-height is normal");
         Assert (Opt_White_Space.Is_Set (R.White_Space)
                 and then R.White_Space.Value = WS_Normal,
                 "quirks: the table's white-space is normal");
      end;
      Assert (Left_Of ("Cell") < 20.0, "quirks: the cell's text starts at the left");
      Assert (Left_Of ("Above") > 200.0, "quirks: text outside the table is centred");
      Assert (Height_Of ("Cell") < Height_Of ("Above") / 2.0,
              "quirks: the cell's line is of the table's own font and line-height");

      Lay_Out (Table_Page ("", " table { text-align: right; font-size: 30px }"));
      Assert (Left_Of ("Cell") > 400.0, "quirks: a sheet's table rule wins");
      declare
         R : constant Style_Rules := Rules ("t");
      begin
         Assert (R.Font_Size.Value = Px (30), "quirks: a sheet's font-size wins");
      end;

      Lay_Out (Table_Page ("<!DOCTYPE html>"));
      Assert (HV.Get_Document_Mode (W) = HV.No_Quirks, "the page is in standards mode");
      declare
         R : constant Style_Rules := Rules ("t");
      begin
         Assert (not Opt_Text_Align.Is_Set (R.Text_Align)
                 and then not Opt_Font_Size.Is_Set (R.Font_Size)
                 and then not Opt_Line_Height.Is_Set (R.Line_Height)
                 and then not Opt_White_Space.Is_Set (R.White_Space),
                 "standards: the table inherits");
      end;
      Assert (Left_Of ("Cell") > 200.0, "standards: the cell's text is centred");
      Assert (abs (Height_Of ("Cell") - Height_Of ("Above")) < 0.5,
              "standards: the cell's line is as tall as its ancestor's");

      Lay_Out (Table_Page (HTML4_Transitional & " ""http://www.w3.org/TR/html4/loose.dtd"">"));
      Assert (HV.Get_Document_Mode (W) = HV.Limited_Quirks, "the page is in limited quirks");
      Assert (Left_Of ("Cell") > 200.0, "limited quirks: the table inherits");

      --  Only a table element: display: table is not one.
      Lay_Out ("<div style=""text-align: center"">"
               & "<div id=""d"" style=""display: table; width: 100%"">"
               & "<div style=""display: table-cell"">Cell</div></div></div>");
      Assert (not Opt_Text_Align.Is_Set (Rules ("d").Text_Align),
              "quirks: a div displayed as a table inherits");
   end Test_Table_Quirk;

   --  Quirks 3.3 and 3.4: no strut, and an inline element without text
   --  or edges is left out. No font opens: a 10px text is 12 tall.
   procedure Test_Line_Height_Quirk is
      procedure Check (Doctype : String; Quirky : Boolean) is
         procedure One (Markup : String; Quirks, Standards : Adi.Core.Pixel_Type) is
            Want : constant Adi.Core.Pixel_Type := (if Quirky then Quirks else Standards);
            Got  : Adi.Core.Pixel_Type;
         begin
            Lay_Out (Doctype & "<style>body { margin: 0 }</style>"
                     & "<div style=""line-height: 40px"">" & Markup
                     & "</div><div style=""font-size: 10px; line-height: 12px"">next</div>");
            Assert (Text_Item ("next") > 0, "the text below is drawn");
            Got := Adi.Widget.Get_Item (+W, Natural'Max (1, Text_Item ("next"))).Geometry.Y;
            Assert (abs (Got - Want) < 0.02,
                    HV.Get_Document_Mode (W)'Image & ": " & Markup & Got'Image & " /=" & Want'Image);
         end One;
      begin
         One ("<span style=""line-height: 20px"">a</span>", 20.0, 40.0);
         One ("<b><span style=""line-height: 20px"">a</span></b>", 20.0, 40.0);
         One ("<b style=""padding-left: 1px""><span style=""line-height: 20px"">a</span></b>", 40.0, 40.0);
         One ("a", 40.0, 40.0);
         One ("<a style=""margin-left: 3px""><svg width=""9"" height=""50""></svg></a>", 50.0, 64.64);
         One ("<br>a", 80.0, 80.0);
         One ("<svg width=""9"" height=""50""></svg><br>a", 90.0, 104.64);

         Lay_Out (Doctype & "<style>body { margin: 0 }</style>"
                  & "<div style=""float: left; width: 50px; height: 30px""></div>"
                  & "<div style=""line-height: 0"">beside</div>");
         Assert (Adi.Widget.Get_Item (+W, Natural'Max (1, Text_Item ("beside"))).Geometry.X = 50.0,
                 "a line without height is beside the float at its top");
      end Check;
   begin
      Section ("line height quirks");
      HV.Set_Quirks_Detection (W, True);
      Check ("", True);
      Check (HTML4_Transitional & " ""http://www.w3.org/TR/html4/loose.dtd"">", True);
      Check ("<!DOCTYPE html>", False);
   end Test_Line_Height_Quirk;

   --  A doctype, or a processing instruction, makes no element.
   procedure Test_Doctype_Node is
      function Blue (Id : String) return Boolean is
         R : constant Style_Rules := Rules (Id);
      begin
         return Opt_Text_Color.Is_Set (R.Color) and then R.Color.Value = RGB (0, 0, 255);
      end Blue;
   begin
      Section ("doctype makes no element");
      Lay_Out ("<!DOCTYPE html><style>body > p { color: #0000ff }</style><p id=""a"">a</p>");
      Assert (Blue ("a"), "body > p matches past a doctype");
      Lay_Out ("<?xml version=""1.0""?><style>body > :first-child { color: #0000ff }</style>"
               & "<p id=""a"">a</p>");
      Assert (Blue ("a"), "body > :first-child past an XML declaration");
      Lay_Out ("<?x it's ?><style>p { color: #0000ff }</style><p id=""a"">don't</p>");
      Assert (Blue ("a") and then Left_Of ("don't") >= 0.0,
              "a processing instruction ends at its first >, quote or not");
      Lay_Out ("<!DOCTYPE html><style>:root > p { color: #0000ff }</style><p id=""a"">a</p>");
      Assert (not Blue ("a"), "the root's children are body's");
   end Test_Doctype_Node;

begin
   Start_Suite ("Html_View quirks");
   --  Made before Start_Suite set the tests' policy.
   HV.Set_Failure_Policy (W, HV.Propagate);
   Test_Detection;
   Test_Setting;
   Test_Table_Quirk;
   Test_Line_Height_Quirk;
   Test_Doctype_Node;
   Finish;
end Html_View_Quirks_Test;
