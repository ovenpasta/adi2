--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with AHT.URL.Encoding;

with Browser_TLDs;

package body Browser_URLs is

   function Lower (S : String) return String
     renames Ada.Characters.Handling.To_Lower;

   --  The five components of RFC 3986, and which are present.
   type Parts is record
      Scheme    : Unbounded_String;
      Authority : Unbounded_String;
      Path      : Unbounded_String;
      Query     : Unbounded_String;
      Fragment  : Unbounded_String;
      Has_Scheme, Has_Authority, Has_Query, Has_Fragment : Boolean := False;
   end record;

   function Is_Scheme_Char (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '+' | '-' | '.');

   function Split (S : String) return Parts is
      P : Parts;
      I : Natural := S'First;
   begin
      --  scheme ":" before any of "/?#"
      declare
         J : Natural := S'First;
      begin
         while J <= S'Last and then Is_Scheme_Char (S (J)) loop
            J := J + 1;
         end loop;
         if J <= S'Last and then S (J) = ':' and then J > S'First
           and then S (S'First) in 'a' .. 'z' | 'A' .. 'Z'
         then
            P.Scheme := To_Unbounded_String (Lower (S (S'First .. J - 1)));
            P.Has_Scheme := True;
            I := J + 1;
         end if;
      end;

      if I + 1 <= S'Last and then S (I .. I + 1) = "//" then
         declare
            J : Natural := I + 2;
         begin
            while J <= S'Last and then S (J) not in '/' | '?' | '#' loop
               J := J + 1;
            end loop;
            P.Authority := To_Unbounded_String (S (I + 2 .. J - 1));
            P.Has_Authority := True;
            I := J;
         end;
      end if;

      declare
         J : Natural := I;
      begin
         while J <= S'Last and then S (J) not in '?' | '#' loop
            J := J + 1;
         end loop;
         P.Path := To_Unbounded_String (S (I .. J - 1));
         I := J;
      end;

      if I <= S'Last and then S (I) = '?' then
         declare
            J : Natural := I + 1;
         begin
            while J <= S'Last and then S (J) /= '#' loop
               J := J + 1;
            end loop;
            P.Query := To_Unbounded_String (S (I + 1 .. J - 1));
            P.Has_Query := True;
            I := J;
         end;
      end if;

      if I <= S'Last and then S (I) = '#' then
         P.Fragment := To_Unbounded_String (S (I + 1 .. S'Last));
         P.Has_Fragment := True;
      end if;

      return P;
   end Split;

   --  RFC 3986, section 5.2.4.
   function Remove_Dot_Segments (Path : String) return String is
      Input  : Unbounded_String := To_Unbounded_String (Path);
      Output : Unbounded_String;

      function Starts (Prefix : String) return Boolean is
        (Length (Input) >= Prefix'Length
         and then Slice (Input, 1, Prefix'Length) = Prefix);

      procedure Drop_Last_Output_Segment is
         S : constant String := To_String (Output);
         K : constant Natural :=
           Ada.Strings.Fixed.Index (S, "/", Ada.Strings.Backward);
      begin
         Output := To_Unbounded_String (if K = 0 then "" else S (S'First .. K - 1));
      end Drop_Last_Output_Segment;
   begin
      while Length (Input) > 0 loop
         if Starts ("../") then
            Delete (Input, 1, 3);
         elsif Starts ("./") then
            Delete (Input, 1, 2);
         elsif Starts ("/./") then
            Replace_Slice (Input, 1, 3, "/");
         elsif To_String (Input) = "/." then
            Input := To_Unbounded_String ("/");
         elsif Starts ("/../") then
            Replace_Slice (Input, 1, 4, "/");
            Drop_Last_Output_Segment;
         elsif To_String (Input) = "/.." then
            Input := To_Unbounded_String ("/");
            Drop_Last_Output_Segment;
         elsif To_String (Input) = "." or else To_String (Input) = ".." then
            Input := Null_Unbounded_String;
         else
            declare
               S     : constant String := To_String (Input);
               Start : constant Positive := (if S (S'First) = '/' then S'First + 1 else S'First);
               K     : Natural := Ada.Strings.Fixed.Index (S (Start .. S'Last), "/");
            begin
               if K = 0 then
                  K := S'Last + 1;
               end if;
               Append (Output, S (S'First .. K - 1));
               Input := To_Unbounded_String (S (K .. S'Last));
            end;
         end if;
      end loop;
      return To_String (Output);
   end Remove_Dot_Segments;

   function Join (P : Parts) return String is
      R : Unbounded_String;
   begin
      if P.Has_Scheme then
         Append (R, P.Scheme & ":");
      end if;
      if P.Has_Authority then
         Append (R, "//" & P.Authority);
      end if;
      Append (R, P.Path);
      if P.Has_Query then
         Append (R, "?" & P.Query);
      end if;
      if P.Has_Fragment then
         Append (R, "#" & P.Fragment);
      end if;
      return To_String (R);
   end Join;

   --  Bytes a request line cannot carry, percent-encoded.
   function Encode (S : String) return String is
      Hex : constant String := "0123456789ABCDEF";
      R   : Unbounded_String;
   begin
      for C of S loop
         if Character'Pos (C) <= 32 or else Character'Pos (C) >= 127 then
            Append (R, '%');
            Append (R, Hex (Character'Pos (C) / 16 + 1));
            Append (R, Hex (Character'Pos (C) mod 16 + 1));
         else
            Append (R, C);
         end if;
      end loop;
      return To_String (R);
   end Encode;

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   --  Resolve for Base and Ref within Max_Length.
   function Resolve_Within (Base, Ref : String) return String is
      B : constant Parts := Split (Base);
      R : constant Parts := Split (Trim (Ref));
      T : Parts;
   begin
      if R.Has_Scheme then
         T := R;
         T.Path := To_Unbounded_String (Remove_Dot_Segments (To_String (R.Path)));
      else
         if R.Has_Authority then
            T.Authority := R.Authority;
            T.Has_Authority := True;
            T.Path := To_Unbounded_String (Remove_Dot_Segments (To_String (R.Path)));
            T.Query := R.Query;
            T.Has_Query := R.Has_Query;
         else
            if Length (R.Path) = 0 then
               T.Path := B.Path;
               T.Query := (if R.Has_Query then R.Query else B.Query);
               T.Has_Query := R.Has_Query or else B.Has_Query;
            else
               if Element (R.Path, 1) = '/' then
                  T.Path := To_Unbounded_String (Remove_Dot_Segments (To_String (R.Path)));
               else
                  --  Merge, section 5.2.3.
                  declare
                     BP : constant String := To_String (B.Path);
                     K  : constant Natural :=
                       Ada.Strings.Fixed.Index (BP, "/", Ada.Strings.Backward);
                     Merged : constant Unbounded_String :=
                       (if B.Has_Authority and then BP = "" then "/" & R.Path
                        elsif K = 0 then R.Path
                        else BP (BP'First .. K) & R.Path);
                  begin
                     T.Path := To_Unbounded_String (Remove_Dot_Segments (To_String (Merged)));
                  end;
               end if;
               T.Query := R.Query;
               T.Has_Query := R.Has_Query;
            end if;
            T.Authority := B.Authority;
            T.Has_Authority := B.Has_Authority;
         end if;
         T.Scheme := B.Scheme;
         T.Has_Scheme := B.Has_Scheme;
         T.Fragment := R.Fragment;
         T.Has_Fragment := R.Has_Fragment;
      end if;
      declare
         Result : constant String := Encode (Join (T));
      begin
         return (if Result'Length > Max_Length then "" else Result);
      end;
   end Resolve_Within;

   function Resolve (Base, Ref : String) return String is
   begin
      if Base'Length > Max_Length or else Ref'Length > Max_Length then
         return "";
      end if;
      return Resolve_Within (Base, Ref);
   end Resolve;

   function Scheme_Of (URL : String) return String is
      P : constant Parts := Split (Trim (URL));
   begin
      return (if P.Has_Scheme then To_String (P.Scheme) else "");
   end Scheme_Of;

   function Is_Web (URL : String) return Boolean is
      P : constant Parts := Split (URL);
   begin
      return P.Has_Scheme
        and then (P.Scheme = "http" or else P.Scheme = "https")
        and then P.Has_Authority
        and then Host_Of (URL) /= "";
   end Is_Web;

   function Without_Fragment (URL : String) return String is
      K : constant Natural := Ada.Strings.Fixed.Index (URL, "#");
   begin
      return (if K = 0 then URL else URL (URL'First .. K - 1));
   end Without_Fragment;

   function Fragment_Of (URL : String) return String is
      K : constant Natural := Ada.Strings.Fixed.Index (URL, "#");
   begin
      return (if K = 0 then "" else URL (K + 1 .. URL'Last));
   end Fragment_Of;

   function Decoded_Fragment (Fragment : String) return String is
      use Ada.Characters.Handling;
      --  Fragment with the % of each malformed escape escaped.
      Escaped : Unbounded_String;
   begin
      for I in Fragment'Range loop
         Append (Escaped, Fragment (I));
         if Fragment (I) = '%'
           and then not (I + 2 <= Fragment'Last
                         and then Is_Hexadecimal_Digit (Fragment (I + 1))
                         and then Is_Hexadecimal_Digit (Fragment (I + 2)))
         then
            Append (Escaped, "25");
         end if;
      end loop;
      return AHT.URL.Encoding.Percent_Decode (To_String (Escaped));
   end Decoded_Fragment;

   function Host_Of (URL : String) return String is
      P : constant Parts := Split (Trim (URL));
      A : constant String := To_String (P.Authority);
      At_Sign : constant Natural := Ada.Strings.Fixed.Index (A, "@", Ada.Strings.Backward);
      H : String renames A ((if At_Sign = 0 then A'First else At_Sign + 1) .. A'Last);
   begin
      if H'Length > 0 and then H (H'First) = '[' then
         declare
            Close : constant Natural := Ada.Strings.Fixed.Index (H, "]");
         begin
            return Lower (if Close = 0 then H (H'First + 1 .. H'Last)
                          else H (H'First + 1 .. Close - 1));
         end;
      end if;
      declare
         Colon : constant Natural := Ada.Strings.Fixed.Index (H, ":");
      begin
         return Lower (if Colon = 0 then H else H (H'First .. Colon - 1));
      end;
   end Host_Of;

   type Octets is array (1 .. 4) of Natural;

   --  A canonical dotted quad: four decimal parts without leading
   --  zeros. Anything else made of digits, dots and hex is a form a
   --  resolver may still read as an address, and is not trusted.
   function Dotted_Quad (Text : String; O : out Octets) return Boolean is
      N : Natural := 1;
      Start : Natural := Text'First;
   begin
      O := [others => 0];
      for K in Text'First .. Text'Last + 1 loop
         if K > Text'Last or else Text (K) = '.' then
            declare
               Part : String renames Text (Start .. K - 1);
            begin
               if N > 4 or else Part'Length = 0 or else Part'Length > 3
                 or else (Part'Length > 1 and then Part (Part'First) = '0')
                 or else (for some C of Part => C not in '0' .. '9')
                 or else Natural'Value (Part) > 255
               then
                  return False;
               end if;
               O (N) := Natural'Value (Part);
               N := N + 1;
               Start := K + 1;
            end;
         end if;
      end loop;
      return N = 5;
   end Dotted_Quad;

   --  Where a host is: on the public internet, on this machine or its
   --  network, or not known for sure.
   type Host_Place is (Public, Local, Doubtful);

   function Place_Of (URL : String) return Host_Place is
      Raw : constant String := Host_Of (URL);
      --  A trailing dot names the same host.
      H : String renames
        Raw (Raw'First .. (if Raw'Length > 1 and then Raw (Raw'Last) = '.' then Raw'Last - 1
                           else Raw'Last));

      function Ends (Suffix : String) return Boolean is
        (H'Length >= Suffix'Length
         and then H (H'Last - Suffix'Length + 1 .. H'Last) = Suffix);

      --  Loopback, private and link-local.
      function Local_V4 (O : Octets) return Boolean is
        (O (1) in 10 | 127
         or else (O (1) = 172 and then O (2) in 16 .. 31)
         or else (O (1) = 192 and then O (2) = 168)
         or else (O (1) = 169 and then O (2) = 254));

      --  This network, multicast and reserved, IETF protocol and
      --  documentation, shared and benchmark ranges.
      function Reserved_V4 (O : Octets) return Boolean is
        (O (1) = 0
         or else O (1) >= 224
         or else (O (1) = 192 and then O (2) = 0 and then O (3) in 0 | 2)
         or else (O (1) = 198 and then O (2) = 51 and then O (3) = 100)
         or else (O (1) = 203 and then O (2) = 0 and then O (3) = 113)
         or else (O (1) = 100 and then O (2) in 64 .. 127)
         or else (O (1) = 198 and then O (2) in 18 .. 19));

      function Place_V4 (O : Octets) return Host_Place is
        (if Local_V4 (O) then Local elsif Reserved_V4 (O) then Doubtful else Public);

      --  The eight groups of an IPv6 address, False for one that will
      --  not parse; an embedded dotted quad fills the last two.
      type Groups is array (1 .. 8) of Natural;
      function IPv6 (G : out Groups) return Boolean is
         Gap   : constant Natural := Ada.Strings.Fixed.Index (H, "::");
         Left  : String renames H (H'First .. (if Gap = 0 then H'Last else Gap - 1));
         Right : String renames H ((if Gap = 0 then H'Last + 1 else Gap + 2) .. H'Last);

         package Natural_Vectors is new Ada.Containers.Vectors (Positive, Natural);

         --  Text's groups; a dotted quad only last of all, Quad_Last.
         function Parse
           (Text : String; Quad_Last : Boolean; V : out Natural_Vectors.Vector) return Boolean
         is
            Start : Natural := Text'First;
         begin
            V.Clear;
            if Text = "" then
               return True;
            end if;
            for K in Text'First .. Text'Last + 1 loop
               if K > Text'Last or else Text (K) = ':' then
                  declare
                     Part : String renames Text (Start .. K - 1);
                     O    : Octets;
                  begin
                     if K > Text'Last and then Ada.Strings.Fixed.Index (Part, ".") > 0 then
                        if not Quad_Last or else not Dotted_Quad (Part, O) then
                           return False;
                        end if;
                        V.Append (O (1) * 256 + O (2));
                        V.Append (O (3) * 256 + O (4));
                     elsif Part'Length in 1 .. 4
                       and then (for all C of Part => C in '0' .. '9' | 'a' .. 'f')
                     then
                        V.Append (Natural'Value ("16#" & Part & "#"));
                     else
                        return False;
                     end if;
                     Start := K + 1;
                  end;
               end if;
            end loop;
            return True;
         end Parse;

         L, R : Natural_Vectors.Vector;
      begin
         G := [others => 0];
         if Ada.Strings.Fixed.Index (Right, "::") > 0
           or else not Parse (Left, Gap = 0, L) or else not Parse (Right, True, R)
         then
            return False;
         end if;
         if Gap = 0 then
            if Natural (L.Length) /= 8 then
               return False;
            end if;
         elsif Natural (L.Length) + Natural (R.Length) > 7 then
            return False;
         end if;
         for K in 1 .. Natural (L.Length) loop
            G (K) := L (K);
         end loop;
         for K in 1 .. Natural (R.Length) loop
            G (8 - Natural (R.Length) + K) := R (K);
         end loop;
         return True;
      end IPv6;

      function Private_V6 (G : Groups) return Boolean is
        ((for all K in 1 .. 7 => G (K) = 0)                               --  ::, ::1
         or else G (1) / 512 = 16#FC00# / 512                             --  fc00::/7
         or else G (1) / 64 = 16#FE80# / 64                               --  fe80::/10
         or else G (1) / 64 = 16#FEC0# / 64);                             --  fec0::/10

      --  The IPv4 address an IPv6 one carries: mapped, compatible,
      --  translated, NAT64 and 6to4.
      function Embedded_V4 (G : Groups; O : out Octets) return Boolean is
         function Zero (A, B : Positive) return Boolean is (for all K in A .. B => G (K) = 0);
      begin
         if (Zero (1, 5) and then G (6) in 0 | 16#FFFF#)
           or else (Zero (1, 4) and then G (5) = 16#FFFF# and then G (6) = 0)
           or else (G (1) = 16#64# and then G (2) = 16#FF9B#
                    and then (for all K in 3 .. 6 => G (K) = 0))
         then
            O := [G (7) / 256, G (7) mod 256, G (8) / 256, G (8) mod 256];
            return True;
         elsif G (1) = 16#2002# then
            O := [G (2) / 256, G (2) mod 256, G (3) / 256, G (3) mod 256];
            return True;
         end if;
         O := [others => 0];
         return False;
      end Embedded_V4;

      --  The last label: a resolver reads a host ending in a number as an
      --  IPv4 address, whatever comes before it.
      Last_Dot : constant Natural :=
        Ada.Strings.Fixed.Index (H, ".", Ada.Strings.Backward);
      Last_Label : String renames
        H ((if Last_Dot = 0 then H'First else Last_Dot + 1) .. H'Last);
      Numeric : constant Boolean :=
        Last_Label /= ""
        and then ((for all C of Last_Label => C in '0' .. '9')
                  or else (Last_Label'Length >= 2
                           and then Last_Label (Last_Label'First) = '0'
                           and then Last_Label (Last_Label'First + 1) = 'x'));

      O : Octets;
      G : Groups;
   begin
      if H = "" or else Ada.Strings.Fixed.Index (H, "%") > 0
        or else Ada.Strings.Fixed.Index (H, "..") > 0
        or else H (H'First) = '.' or else H (H'Last) = '.'
      then
         return Doubtful;
      elsif Ada.Strings.Fixed.Index (H, ":") > 0 then
         if not IPv6 (G) then
            return Doubtful;
         elsif Private_V6 (G) then
            return Local;
         elsif Embedded_V4 (G, O) then
            return Place_V4 (O);
         elsif G (1) >= 16#FF00#                                     --  multicast
           or else (G (1) = 16#2001# and then G (2) in 0 | 16#DB8#)  --  Teredo, documentation
           or else (G (1) = 16#64# and then G (2) = 16#FF9B# and then G (3) = 1)  --  local NAT64
           or else (G (1) = 16#100# and then (for all K in 2 .. 4 => G (K) = 0))  --  discard
         then
            return Doubtful;
         end if;
         return Public;
      elsif Numeric then
         if not Dotted_Quad (H, O) then
            return Doubtful;
         end if;
         return Place_V4 (O);
      elsif H = "localhost" or else Ends (".localhost") or else Ends (".local")
        or else Ends (".internal") or else Ends (".home.arpa")
        or else H = "localhost.localdomain"
        or else Ada.Strings.Fixed.Index (H, ".") = 0
      then
         return Local;
      end if;
      return Public;
   end Place_Of;

   function Is_Private (URL : String) return Boolean is (Place_Of (URL) /= Public);
   function Is_Local (URL : String) return Boolean is (Place_Of (URL) = Local);

   function Is_Local_Page (URL : String; Dialled_Private : Boolean) return Boolean is
     (Is_Private (URL) and then Dialled_Private);

   function Follows_Redirect
     (From, To       : String;
      Dialled_Public : Boolean;
      Allow_Private  : Boolean;
      Public_Origin  : in out Boolean) return Boolean is
   begin
      Public_Origin := Public_Origin or else Dialled_Public or else not Is_Private (From);
      return Is_Web (To)
        and then ((Allow_Private and then not Public_Origin) or else not Is_Private (To));
   end Follows_Redirect;

   function Is_Public_Address (Address : String) return Boolean is
     (Address /= ""
      and then (if Ada.Strings.Fixed.Index (Address, ":") > 0
                then (for all C of Address => C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' | '.' | ':')
                else (for all C of Address => C in '0' .. '9' | '.'))
      and then Place_Of
                 (if Ada.Strings.Fixed.Index (Address, ":") > 0
                  then "http://[" & Address & "]/" else "http://" & Address & "/") = Public);

   ---------------------------------------------------------------------------
   --  The address bar.
   ---------------------------------------------------------------------------

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.VT | ASCII.FF | ASCII.CR);

   --  The bounds of S without the white space around it.
   procedure Trim_Bounds (S : String; First, Last : out Natural) is
   begin
      First := S'First;
      Last := S'Last;
      while First <= Last and then Is_Space (S (First)) loop
         First := First + 1;
      end loop;
      while Last >= First and then Is_Space (S (Last)) loop
         Last := Last - 1;
      end loop;
   end Trim_Bounds;

   --  Schemes read as such without a "//" after them; any other name
   --  before a ":" may be a host with a port.
   Known_Schemes : constant String :=
     " about blob chrome data file filesystem ftp http https javascript mailto news"
     & " sftp sms ssh tel urn vbscript view-source ws wss ";

   --  Name, lower case, is one of Known_Schemes.
   function Is_Known_Scheme (Name : String) return Boolean is
      From : Positive := Known_Schemes'First;
      K    : Natural;
   begin
      if Name'Length = 0 then
         return False;
      end if;
      loop
         K := Ada.Strings.Fixed.Index (Known_Schemes, Name, From);
         exit when K = 0;
         if K > Known_Schemes'First and then Known_Schemes (K - 1) = ' '
           and then K + Name'Length <= Known_Schemes'Last
           and then Known_Schemes (K + Name'Length) = ' '
         then
            return True;
         end if;
         From := K + 1;
      end loop;
      return False;
   end Is_Known_Scheme;

   function Is_TLD (Label : String) return Boolean is
      Probe : Browser_TLDs.Name := [others => ' '];
      Low   : Natural := 1;
      High  : Natural := Browser_TLDs.Count;
   begin
      if Label'Length = 0 then
         return False;
      elsif (for some C of Label => Character'Pos (C) >= 128) then
         declare
            A : constant String := To_ASCII_Label (Label);
         begin
            return A /= "" and then Is_TLD (A);
         end;
      elsif Label'Length > Browser_TLDs.Name_Length then
         return False;
      end if;
      Probe (1 .. Label'Length) := Lower (Label);
      while Low <= High loop
         declare
            Mid : constant Positive := (Low + High) / 2;
         begin
            if Browser_TLDs.Names (Mid) = Probe then
               return True;
            elsif Browser_TLDs.Names (Mid) < Probe then
               Low := Mid + 1;
            else
               High := Mid - 1;
            end if;
         end;
      end loop;
      return False;
   end Is_TLD;

   function To_ASCII_Label (Label : String) return String is
      type Code_Points is array (1 .. Max_Label_Length) of Natural;
      Points : Code_Points := [others => 0];
      N      : Natural := 0;
      I      : Natural := Label'First;

      --  Upper case folded where it is one code point away: Latin-1,
      --  Greek and Cyrillic.
      function Fold (C : Natural) return Natural is
        (if C in 16#41# .. 16#5A# then C + 32
         elsif C in 16#C0# .. 16#DE# and then C /= 16#D7# then C + 32
         elsif C in 16#391# .. 16#3A9# and then C /= 16#3A2# then C + 32
         elsif C in 16#410# .. 16#42F# then C + 32
         elsif C in 16#400# .. 16#40F# then C + 80
         else C);

      Base : constant := 36;
      T_Min : constant := 1;
      T_Max : constant := 26;

      function Digit (D : Natural) return Character is
        (if D < 26 then Character'Val (Character'Pos ('a') + D)
         else Character'Val (Character'Pos ('0') + D - 26));

      function Adapt (Delta_In, Points_So_Far : Natural; First : Boolean) return Natural is
         D : Natural := (if First then Delta_In / 700 else Delta_In / 2);
         K : Natural := 0;
      begin
         D := D + D / Points_So_Far;
         while D > ((Base - T_Min) * T_Max) / 2 loop
            D := D / (Base - T_Min);
            K := K + Base;
         end loop;
         return K + ((Base - T_Min + 1) * D) / (D + 38);
      end Adapt;

      R : Unbounded_String;
   begin
      --  Decode, refusing what is not UTF-8.
      while I <= Label'Last loop
         declare
            B : constant Natural := Character'Pos (Label (I));
            Len : constant Natural :=
              (if B < 16#80# then 1 elsif B in 16#C2# .. 16#DF# then 2
               elsif B in 16#E0# .. 16#EF# then 3 elsif B in 16#F0# .. 16#F4# then 4 else 0);
            C : Natural;
         begin
            if Len = 0 or else I + Len - 1 > Label'Last or else N = Max_Label_Length then
               return "";
            end if;
            C := (case Len is
                     when 1 => B,
                     when 2 => B mod 32,
                     when 3 => B mod 16,
                     when others => B mod 8);
            for K in I + 1 .. I + Len - 1 loop
               if Character'Pos (Label (K)) / 64 /= 2 then
                  return "";
               end if;
               C := C * 64 + Character'Pos (Label (K)) mod 64;
            end loop;
            if (Len = 3 and then (C < 16#800# or else C in 16#D800# .. 16#DFFF#))
              or else (Len = 4 and then C not in 16#1_0000# .. 16#10_FFFF#)
            then
               return "";
            end if;
            N := N + 1;
            Points (N) := Fold (C);
            I := I + Len;
         end;
      end loop;

      if (for all K in 1 .. N => Points (K) < 128) then
         for K in 1 .. N loop
            Append (R, Character'Val (Points (K)));
         end loop;
         return To_String (R);
      end if;

      --  RFC 3492, section 6.3.
      Append (R, "xn--");
      for K in 1 .. N loop
         if Points (K) < 128 then
            Append (R, Character'Val (Points (K)));
         end if;
      end loop;
      declare
         B_Count : constant Natural := Length (R) - 4;
         H       : Natural := B_Count;
         Next    : Natural := 128;
         D       : Natural := 0;
         Bias    : Natural := 72;
      begin
         if B_Count > 0 then
            Append (R, '-');
         end if;
         while H < N loop
            declare
               M : Natural := Natural'Last;
            begin
               for K in 1 .. N loop
                  if Points (K) >= Next and then Points (K) < M then
                     M := Points (K);
                  end if;
               end loop;
               D := D + (M - Next) * (H + 1);
               Next := M;
            end;
            for K in 1 .. N loop
               if Points (K) < Next then
                  D := D + 1;
               elsif Points (K) = Next then
                  declare
                     Q : Natural := D;
                     T : Natural;
                     Step : Natural := Base;
                  begin
                     loop
                        T := (if Step <= Bias then T_Min
                              elsif Step >= Bias + T_Max then T_Max
                              else Step - Bias);
                        exit when Q < T;
                        Append (R, Digit (T + (Q - T) mod (Base - T)));
                        Q := (Q - T) / (Base - T);
                        Step := Step + Base;
                     end loop;
                     Append (R, Digit (Q));
                  end;
                  Bias := Adapt (D, H + 1, H = B_Count);
                  D := 0;
                  H := H + 1;
               end if;
            end loop;
            D := D + 1;
            Next := Next + 1;
         end loop;
      end;
      return (if Length (R) > Max_Label_Length then "" else To_String (R));
   end To_ASCII_Label;

   --  S with the full stops IDNA reads as label separators (U+3002,
   --  U+FF0E, U+FF61) as ".".
   function Map_Dots (S : String) return String is
      R : Unbounded_String;
      I : Natural := S'First;
   begin
      while I <= S'Last loop
         if I + 2 <= S'Last
           and then (S (I .. I + 2) = Character'Val (16#E3#) & Character'Val (16#80#)
                                      & Character'Val (16#82#)
                     or else S (I .. I + 2) = Character'Val (16#EF#) & Character'Val (16#BC#)
                                              & Character'Val (16#8E#)
                     or else S (I .. I + 2) = Character'Val (16#EF#) & Character'Val (16#BD#)
                                              & Character'Val (16#A1#))
         then
            Append (R, '.');
            I := I + 3;
         else
            Append (R, S (I));
            I := I + 1;
         end if;
      end loop;
      return To_String (R);
   end Map_Dots;

   --  White space in S, ASCII or a no-break or ideographic space.
   function Has_Space (S : String) return Boolean is
     ((for some C of S => Is_Space (C))
      or else Ada.Strings.Fixed.Index (S, Character'Val (16#C2#) & Character'Val (16#A0#)) > 0
      or else Ada.Strings.Fixed.Index
                (S, Character'Val (16#E3#) & Character'Val (16#80#) & Character'Val (16#80#)) > 0);

   --  Name, its separators mapped, each label lower case and a
   --  non-ASCII one punycoded, appended to R; empty labels are kept
   --  empty. False when a label cannot be converted.
   function Append_Host (R : in out Unbounded_String; Name : String) return Boolean is
      M     : constant String := Map_Dots (Name);
      Start : Natural := M'First;
   begin
      for K in M'First .. M'Last + 1 loop
         if K > M'Last or else M (K) = '.' then
            if K > Start then
               declare
                  A : constant String := To_ASCII_Label (M (Start .. K - 1));
               begin
                  if A = "" then
                     return False;
                  end if;
                  Append (R, A);
               end;
            end if;
            if K <= M'Last then
               Append (R, '.');
            end if;
            Start := K + 1;
         end if;
      end loop;
      return True;
   end Append_Host;

   --  ":" and a port, 0 .. 65535.
   function Valid_Port (P : String) return Boolean is
     (P'Length in 2 .. 6 and then P (P'First) = ':'
      and then (for all C of P (P'First + 1 .. P'Last) => C in '0' .. '9')
      and then Natural'Value (P (P'First + 1 .. P'Last)) <= 65_535);

   function Classify (Text : String) return Input is
      First, Last : Natural;

      function Refused (Scheme : String; Credentials : Boolean := False) return Input is
        ((Kind => Refuse, Text => To_Unbounded_String (Scheme), Explicit => False,
          Credentials => Credentials));

      --  An http or https URL as written, its host lower case and
      --  punycoded.
      function Explicit_URL (S : String) return Input is
         Sep      : constant Natural := Ada.Strings.Fixed.Index (S, "://");
         Auth_End : Natural := Sep + 3;
         R        : Unbounded_String;
      begin
         while Auth_End <= S'Last and then S (Auth_End) not in '/' | '?' | '#' loop
            Auth_End := Auth_End + 1;
         end loop;
         declare
            Authority : String renames S (Sep + 3 .. Auth_End - 1);
            At_Sign   : constant Natural :=
              Ada.Strings.Fixed.Index (Authority, "@", Ada.Strings.Backward);
            Host_Port : String renames
              Authority ((if At_Sign = 0 then Authority'First else At_Sign + 1) .. Authority'Last);
            Colon     : constant Natural := Ada.Strings.Fixed.Index (Host_Port, ":");
         begin
            --  A host with a space or a percent sign, an IPv6 zone's
            --  among them, is no name to look up.
            if Has_Space (Host_Port) or else Ada.Strings.Fixed.Index (Host_Port, "%") > 0 then
               return Refused ("");
            end if;
            Append (R, S (S'First .. Sep + 2));
            Append (R, Authority (Authority'First .. Host_Port'First - 1));
            if Host_Port'Length > 0 and then Host_Port (Host_Port'First) = '[' then
               Append (R, Lower (Host_Port));
            elsif not Append_Host
                        (R, Host_Port (Host_Port'First
                                       .. (if Colon = 0 then Host_Port'Last else Colon - 1)))
            then
               return Refused ("");
            else
               Append (R, Host_Port ((if Colon = 0 then Host_Port'Last + 1 else Colon)
                                     .. Host_Port'Last));
            end if;
            Append (R, S (Auth_End .. S'Last));
         end;
         declare
            URL : constant String := Resolve (To_String (R), To_String (R));
         begin
            return (if Is_Web (URL)
                    then (Kind => Navigate, Text => To_Unbounded_String (URL), Explicit => True,
                          Credentials => False)
                    else Refused (""));
         end;
      end Explicit_URL;
   begin
      Trim_Bounds (Text, First, Last);
      declare
         T : String renames Text (First .. Last);

         function Searched return Input is
           ((Kind => Search, Text => To_Unbounded_String (T), Explicit => False,
             Credentials => False));
      begin
         if T'Length = 0 or else T'Length > Max_Length
           or else (for some C of T =>
                      (Character'Pos (C) < 32 and then not Is_Space (C))
                      or else Character'Pos (C) = 127)
         then
            return Refused ("");
         end if;

         --  "?" asks for a search, whatever follows.
         if T (T'First) = '?' then
            declare
               Q_First, Q_Last : Natural;
            begin
               Trim_Bounds (T (T'First + 1 .. T'Last), Q_First, Q_Last);
               if Q_Last < Q_First then
                  return Refused ("");
               end if;
               return (Kind => Search, Text => To_Unbounded_String (T (Q_First .. Q_Last)),
                       Explicit => False, Credentials => False);
            end;
         end if;

         --  user:password@host, as the first word, is not searched for;
         --  a known scheme in its place is read as one, below.
         declare
            Word_End : Natural := T'First;
         begin
            while Word_End <= T'Last and then not Is_Space (T (Word_End)) loop
               Word_End := Word_End + 1;
            end loop;
            declare
               Word    : String renames T (T'First .. Word_End - 1);
               At_Sign : constant Natural := Ada.Strings.Fixed.Index (Word, "@");
               Colon   : constant Natural := Ada.Strings.Fixed.Index (Word, ":");
            begin
               if At_Sign > 0 and then Colon > Word'First and then Colon < At_Sign
                 and then Ada.Strings.Fixed.Index (Word (Word'First .. At_Sign), "/") = 0
                 and then not Is_Known_Scheme (Lower (Word (Word'First .. Colon - 1)))
               then
                  return Refused ("", Credentials => True);
               end if;
            end;
         end;

         --  A scheme: any followed by //, or a known one. A known one
         --  without // and with white space after it is text.
         declare
            J : Natural := T'First;
         begin
            while J <= T'Last and then Is_Scheme_Char (T (J)) loop
               J := J + 1;
            end loop;
            if J > T'First and then J <= T'Last and then T (J) = ':'
              and then T (T'First) in 'a' .. 'z' | 'A' .. 'Z'
            then
               declare
                  Scheme  : constant String := Lower (T (T'First .. J - 1));
                  Slashes : constant Boolean := J + 2 <= T'Last and then T (J + 1 .. J + 2) = "//";
               begin
                  if Slashes
                    or else Is_Known_Scheme (Scheme)
                  then
                     if not Slashes and then Has_Space (T) then
                        return Searched;
                     elsif Scheme not in "http" | "https" then
                        return Refused (Scheme);
                     elsif Slashes then
                        return Explicit_URL (T);
                     end if;
                     --  http:host, as http://host.
                     declare
                        K : Natural := J + 1;
                        R : Unbounded_String := To_Unbounded_String (Scheme);
                     begin
                        Append (R, "://");
                        while K <= T'Last and then T (K) = '/' loop
                           K := K + 1;
                        end loop;
                        Append (R, T (K .. T'Last));
                        return Explicit_URL (To_String (R));
                     end;
                  end if;
               end;
            end if;
         end;

         if Has_Space (T) then
            return Searched;
         end if;

         declare
            Host_End : Natural := T'First;
         begin
            while Host_End <= T'Last and then T (Host_End) not in '/' | '?' | '#' loop
               Host_End := Host_End + 1;
            end loop;
            declare
               Raw_H : String renames T (T'First .. Host_End - 1);
               Rest  : String renames T (Host_End .. T'Last);
               At_Sign : constant Natural := Ada.Strings.Fixed.Index (Raw_H, "@");
               H     : constant String := Map_Dots (Raw_H);

               Host_Port : Unbounded_String;
               URL       : Unbounded_String;
            begin
               --  user:password@host is not searched for.
               if At_Sign > 0
                 and then Ada.Strings.Fixed.Index (Raw_H (Raw_H'First .. At_Sign), ":") > 0
               then
                  return Refused ("", Credentials => True);
               elsif H'Length = 0 or else At_Sign > 0 then
                  return Searched;
               end if;

               if H (H'First) = '[' then
                  declare
                     Close : constant Natural := Ada.Strings.Fixed.Index (H, "]");
                  begin
                     if Close = 0 or else Close = H'First + 1
                       or else Ada.Strings.Fixed.Index (H (H'First .. Close), ":") = 0
                       or else not (for all C of H (H'First + 1 .. Close - 1) =>
                                      C in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' | ':' | '.')
                       or else (Close < H'Last and then not Valid_Port (H (Close + 1 .. H'Last)))
                     then
                        return Searched;
                     end if;
                     Host_Port := To_Unbounded_String (Lower (H));
                  end;
               else
                  declare
                     Colon : constant Natural := Ada.Strings.Fixed.Index (H, ":");
                     Name  : String renames
                       H (H'First .. (if Colon = 0 then H'Last else Colon - 1));
                     Port  : String renames H ((if Colon = 0 then H'Last + 1 else Colon) .. H'Last);
                     --  A trailing dot names the same host.
                     Bare  : String renames
                       Name (Name'First .. (if Name'Length > 1 and then Name (Name'Last) = '.'
                                            then Name'Last - 1 else Name'Last));
                     Last_Dot : constant Natural :=
                       Ada.Strings.Fixed.Index (Bare, ".", Ada.Strings.Backward);
                     Last_Label : String renames
                       Bare ((if Last_Dot = 0 then Bare'First else Last_Dot + 1) .. Bare'Last);
                     Low_Bare : constant String := Lower (Bare);
                     Has_Path : constant Boolean :=
                       Rest'Length > 0 and then Rest (Rest'First) = '/';

                     function Ends (Suffix : String) return Boolean is
                       (Low_Bare'Length > Suffix'Length
                        and then Low_Bare (Low_Bare'Last - Suffix'Length + 1 .. Low_Bare'Last)
                                 = Suffix);

                     O : Octets;
                  begin
                     if (Port'Length > 0 and then not Valid_Port (Port))
                       or else Bare'Length = 0 or else Bare (Bare'First) = '.'
                       or else Bare (Bare'Last) = '.'
                       or else Ada.Strings.Fixed.Index (Bare, "..") > 0
                       or else not (for all C of Bare =>
                                      C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.'
                                      or else Character'Pos (C) >= 128)
                     then
                        return Searched;
                     end if;

                     --  Digits and dots meant as an address, but not a
                     --  canonical one: neither opened nor sent away.
                     if Last_Dot > 0 and then (for all C of Bare => C in '0' .. '9' | '.')
                       and then not Dotted_Quad (Bare, O)
                       and then (Port'Length > 0 or else Has_Path
                                 or else Ada.Strings.Fixed.Count (Bare, ".") = 3)
                     then
                        return Refused ("");
                     end if;

                     if not (Dotted_Quad (Bare, O)
                             or else Low_Bare = "localhost" or else Ends (".localhost")
                             or else ((Port'Length > 0 or else Has_Path)
                                      and then (for some C of Bare =>
                                                  C in 'a' .. 'z' | 'A' .. 'Z'
                                                  or else Character'Pos (C) >= 128))
                             or else (Last_Dot > 0
                                      and then (Is_TLD (Last_Label) or else Ends (".local")
                                                or else Ends (".internal"))))
                     then
                        return Searched;
                     end if;

                     if not Append_Host (Host_Port, Name) then
                        return Searched;
                     end if;
                     Append (Host_Port, Port);
                  end;
               end if;

               Append (URL, "http://");
               Append (URL, Host_Port);
               Append (URL, "/");
               if not Is_Private (To_String (URL)) then
                  URL := To_Unbounded_String ("https://");
               else
                  URL := To_Unbounded_String ("http://");
               end if;
               Append (URL, Host_Port);
               Append (URL, Rest);
               declare
                  Resolved : constant String := Resolve (To_String (URL), To_String (URL));
               begin
                  return (if Resolved = "" then Refused ("")
                          else (Kind => Navigate, Text => To_Unbounded_String (Resolved),
                                Explicit => False, Credentials => False));
               end;
            end;
         end;
      end;
   end Classify;

   function Search_URL (Template, Query : String) return String is
      Hex : constant String := "0123456789ABCDEF";
      K   : constant Natural := Ada.Strings.Fixed.Index (Template, "%s");
      Sep : constant Natural := Ada.Strings.Fixed.Index (Template, "://");
      R   : Unbounded_String;

      --  Where the authority ends: its first /, ? or #.
      function Authority_End return Natural is
      begin
         for I in Sep + 3 .. Template'Last loop
            if Template (I) in '/' | '?' | '#' then
               return I;
            end if;
         end loop;
         return Template'Last + 1;
      end Authority_End;
   begin
      if K = 0 or else Sep = 0 or else K < Authority_End
        or else Query'Length = 0 or else Template'Length > Max_Length
        or else Query'Length > Max_Length
      then
         return "";
      end if;
      Append (R, Template (Template'First .. K - 1));
      for C of Query loop
         if C in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' then
            Append (R, C);
         elsif C = ' ' then
            Append (R, '+');
         else
            Append (R, '%');
            Append (R, Hex (Character'Pos (C) / 16 + 1));
            Append (R, Hex (Character'Pos (C) mod 16 + 1));
         end if;
      end loop;
      Append (R, Template (K + 2 .. Template'Last));
      if Length (R) > Max_Length or else not Is_Web (To_String (R)) then
         return "";
      end if;
      return To_String (R);
   end Search_URL;

   function Is_Name_Lookup_Failure (Message : String) return Boolean is
     (Ada.Strings.Fixed.Index (Message, Name_Lookup_Marker) > 0);

   function Is_Connect_Timeout (Message : String) return Boolean is
     (Ada.Strings.Fixed.Index (Message, Connect_Timeout_Marker) > 0);

   function Follows_Refresh
     (From, To       : String;
      Seconds        : Natural;
      Dialled_Public : Boolean;
      Hops_Left      : Natural;
      Public_Origin  : in out Boolean) return Refresh_Action is
   begin
      if To = "" or else Without_Fragment (To) = Without_Fragment (From) then
         return Ignore;
      elsif not Is_Web (To) then
         return Refuse_Scheme;
      elsif not Follows_Redirect (From, To, Dialled_Public, Allow_Private => True,
                                  Public_Origin => Public_Origin)
      then
         return Refuse_Private;
      elsif Downgrades (From, To) then
         return Offer_Insecure;
      elsif Seconds > Refresh_Wait then
         return Offer_Later;
      elsif Hops_Left = 0 then
         return Offer_Spent;
      end if;
      return Follow;
   end Follows_Refresh;

end Browser_URLs;
