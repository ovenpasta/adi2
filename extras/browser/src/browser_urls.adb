--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
with Ada.Containers.Vectors;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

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

   function From_Input (Text : String) return String is
      T : constant String := Trim (Text);
   begin
      if T = "" or else T'Length > Max_Length
        or else (for some C of T => C = ' ' or else Character'Pos (C) < 32)
      then
         return "";
      elsif Ada.Strings.Fixed.Index (T, "://") > 0 then
         return Resolve (T, T);
      else
         return Resolve ("https://" & T, "https://" & T);
      end if;
   end From_Input;

   function Without_Fragment (URL : String) return String is
      K : constant Natural := Ada.Strings.Fixed.Index (URL, "#");
   begin
      return (if K = 0 then URL else URL (URL'First .. K - 1));
   end Without_Fragment;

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

         function Parse (Text : String; V : out Natural_Vectors.Vector) return Boolean is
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
                        if not Dotted_Quad (Part, O) then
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
           or else not Parse (Left, L) or else not Parse (Right, R)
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

end Browser_URLs;
