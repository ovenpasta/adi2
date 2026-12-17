--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Interfaces.C.Strings;

--  An Ada string handed to C as text and a byte count, as SDL_ttf takes
--  it. A text ends at its first NUL: C keeps no more of a TTF_Text, so
--  every measure of a text stops there too. C is given a copy of the
--  bytes before the NUL followed by a NUL, as SDL_ttf reads the byte at
--  the count it is given.
private package Adi.C_Text is

   ---------------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ---------------------------------------------------------------------------

   --  The bytes a copy holds on the stack: a longer text is copied to the
   --  heap.
   Stack_Bytes : constant := 256;

   --  The index of S's last character before its first NUL: S'Last when
   --  it has none, S'First - 1 when it is empty or starts with one.
   function Shown_Last (S : String) return Integer;

   --  Calls Call with a NUL-terminated copy of S (S'First .. Shown_Last
   --  (S)) and its length, valid for the call alone; the copy is released
   --  when Call returns or raises.
   procedure With_Text
     (S    : String;
      Call : not null access procedure
        (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t));

   --  The heap copies With_Text holds now: counted in a development build
   --  alone, 0 in any other.
   function Heap_Copies return Natural;

end Adi.C_Text;
