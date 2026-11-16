--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Characters.Handling;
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

   function Resolve (Base, Ref : String) return String is
      B : constant Parts := Split (Base);
      R : constant Parts := Split (Trim (Ref));
      T : Parts;
   begin
      if Base'Length > Max_Length or else Ref'Length > Max_Length then
         return "";
      end if;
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
                     Merged : constant String :=
                       (if B.Has_Authority and then BP = "" then "/" & To_String (R.Path)
                        elsif K = 0 then To_String (R.Path)
                        else BP (BP'First .. K) & To_String (R.Path));
                  begin
                     T.Path := To_Unbounded_String (Remove_Dot_Segments (Merged));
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
      return Encode (Join (T));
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
        and then Length (P.Authority) > 0;
   end Is_Web;

   function From_Input (Text : String) return String is
      T : constant String := Trim (Text);
   begin
      if T = "" or else (for some C of T => C = ' ' or else Character'Pos (C) < 32) then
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
      H : constant String := (if At_Sign = 0 then A else A (At_Sign + 1 .. A'Last));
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

   function Is_Private (URL : String) return Boolean is
      H : constant String := Host_Of (URL);

      function Ends (Suffix : String) return Boolean is
        (H'Length >= Suffix'Length
         and then H (H'Last - Suffix'Length + 1 .. H'Last) = Suffix);

      --  The four octets of a dotted IPv4 literal, or False.
      type Octets is array (1 .. 4) of Natural;
      function IPv4 (O : out Octets) return Boolean is
         N : Natural := 1;
         V : Natural := 0;
         Digits_Seen : Boolean := False;
      begin
         O := [others => 0];
         for C of H loop
            if C in '0' .. '9' then
               V := V * 10 + Character'Pos (C) - 48;
               Digits_Seen := True;
               if V > 255 then
                  return False;
               end if;
            elsif C = '.' and then Digits_Seen and then N < 4 then
               O (N) := V;
               N := N + 1;
               V := 0;
               Digits_Seen := False;
            else
               return False;
            end if;
         end loop;
         O (4) := V;
         return N = 4 and then Digits_Seen;
      end IPv4;

      O : Octets;
   begin
      if H = "" then
         return False;
      elsif Ada.Strings.Fixed.Index (H, ":") > 0 then
         return H = "::1" or else H = "::"
           or else (H'Length >= 2 and then H (H'First .. H'First + 1) in "fc" | "fd")
           or else (H'Length >= 3 and then H (H'First .. H'First + 2) in "fe8" | "fe9" | "fea" | "feb")
           or else (H'Length > 7 and then H (H'First .. H'First + 6) = "::ffff:");
      elsif IPv4 (O) then
         return O (1) in 0 | 10 | 127
           or else (O (1) = 172 and then O (2) in 16 .. 31)
           or else (O (1) = 192 and then O (2) = 168)
           or else (O (1) = 169 and then O (2) = 254)
           or else (O (1) = 100 and then O (2) in 64 .. 127);
      else
         return H = "localhost" or else Ends (".localhost") or else Ends (".local")
           or else Ada.Strings.Fixed.Index (H, ".") = 0;
      end if;
   end Is_Private;

end Browser_URLs;
