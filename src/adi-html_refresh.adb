--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.HTML_Refresh is

   use Ada.Strings.Unbounded;

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.FF | ASCII.CR);

   function Parse (Content : String) return Refresh is
      I       : Natural := Content'First;
      Seconds : Natural := 0;
      Digits_Read : Boolean := False;

      procedure Skip_Spaces is
      begin
         while I <= Content'Last and then Is_Space (Content (I)) loop
            I := I + 1;
         end loop;
      end Skip_Spaces;

      function At_Char (C : Character) return Boolean is
        (I <= Content'Last and then Content (I) = C);

      --  The character at I is C, either case; if so, I moves past it.
      function Take (C : Character) return Boolean is
      begin
         if I <= Content'Last
           and then Content (I) in C | Character'Val (Character'Pos (C) - 32)
         then
            I := I + 1;
            return True;
         end if;
         return False;
      end Take;
   begin
      Skip_Spaces;

      --  The delay: digits, else a point must follow.
      while I <= Content'Last and then Content (I) in '0' .. '9' loop
         declare
            D : constant Natural := Character'Pos (Content (I)) - Character'Pos ('0');
         begin
            Seconds :=
              (if Seconds > (Natural'Last - D) / 10 then Natural'Last else Seconds * 10 + D);
         end;
         Digits_Read := True;
         I := I + 1;
      end loop;
      if not Digits_Read and then not At_Char ('.') then
         return No_Refresh;
      end if;
      --  Digits and points after it are ignored.
      while I <= Content'Last and then Content (I) in '0' .. '9' | '.' loop
         I := I + 1;
      end loop;

      if I <= Content'Last then
         if not (Content (I) in ';' | ',' or else Is_Space (Content (I))) then
            return No_Refresh;
         end if;
         Skip_Spaces;
         if I <= Content'Last and then Content (I) in ';' | ',' then
            I := I + 1;
         end if;
         Skip_Spaces;
      end if;

      if I > Content'Last then
         return (Present => True, Seconds => Seconds, URL => Null_Unbounded_String);
      end if;

      declare
         --  Where the URL starts when "url=" is not all there.
         Remainder : constant Positive := I;
         Quote     : Character := ASCII.NUL;
         Start     : Positive;
         Stop      : Natural := Content'Last;
         Parse_All : Boolean := False;
      begin
         if Take ('u') then
            if Take ('r') and then Take ('l') then
               Skip_Spaces;
               if At_Char ('=') then
                  I := I + 1;
                  Skip_Spaces;
               else
                  Parse_All := True;
               end if;
            else
               Parse_All := True;
            end if;
         end if;

         if Parse_All then
            Start := Remainder;
         else
            --  Skip quotes.
            if I <= Content'Last and then Content (I) in ''' | '"' then
               Quote := Content (I);
               I := I + 1;
            end if;
            Start := I;
            if Quote /= ASCII.NUL then
               for K in Start .. Content'Last loop
                  if Content (K) = Quote then
                     Stop := K - 1;
                     exit;
                  end if;
               end loop;
            end if;
         end if;
         --  The URL parser drops trailing spaces.
         while Stop >= Start and then Is_Space (Content (Stop)) loop
            Stop := Stop - 1;
         end loop;

         --  It drops tabs and line breaks anywhere.
         declare
            URL : Unbounded_String;
         begin
            for K in Start .. Stop loop
               if Content (K) not in ASCII.HT | ASCII.LF | ASCII.CR then
                  Append (URL, Content (K));
               end if;
            end loop;
            return (Present => True, Seconds => Seconds, URL => URL);
         end;
      end;
   end Parse;

   Pragma_Name : constant String := "refresh";

   function Is_Refresh (Http_Equiv : String) return Boolean is
     (Http_Equiv'Length = Pragma_Name'Length
      and then (for all K in Pragma_Name'Range =>
                  Http_Equiv (Http_Equiv'First + K - 1)
                    in Pragma_Name (K) | Character'Val (Character'Pos (Pragma_Name (K)) - 32)));

end Adi.HTML_Refresh;
