package body Wuffs.Base.Tokens with SPARK_Mode is

   -----------------------
   -- Compact_Retaining --
   -----------------------

   procedure Compact_Retaining
     (Data                  : in out U64_Array;
      M                     : in out Token_Buffer_Meta;
      History_Retain_Length : U64;
      N                     : out Index)
   is
      Old_Ri : constant Index := M.Ri;
      New_Ri : constant Index :=
        (if U64 (Old_Ri) <= History_Retain_Length
         then Old_Ri else Index (History_Retain_Length));
      Start  : constant Index := Old_Ri - New_Ri;
      New_Wi : constant Index := M.Wi - Start;
   begin
      if not Is_Valid (Data, M) then
         N := 0;
         return;
      end if;
      if New_Wi /= 0 and then Start /= 0 then
         --  Source and destination overlap when Start < New_Wi; an Ada
         --  slice assignment has memmove semantics.
         Data (Data'First .. Data'First + (New_Wi - 1)) :=
           Data (Data'First + Start .. Data'First + Start + (New_Wi - 1));
      end if;
      M :=
        (Wi     => New_Wi,
         Ri     => New_Ri,
         Pos    => Ints.Sat_Add_U64 (M.Pos, U64 (Start)),
         Closed => M.Closed);
      N := Start;
   end Compact_Retaining;

   -------------
   -- Compact --
   -------------

   procedure Compact (Data : in out U64_Array; M : in out Token_Buffer_Meta; N : out Index) is
   begin
      Compact_Retaining (Data, M, 0, N);
   end Compact;

   ----------
   -- Save --
   ----------

   procedure Save (M : in out Token_Buffer_Meta; W : Token_Writer) is
   begin
      M := (M with delta Wi => W.Iop);
   end Save;

   procedure Save (M : in out Token_Buffer_Meta; R : Token_Reader) is
   begin
      M := (M with delta Ri => R.Iop);
   end Save;

   ------------
   -- Reload --
   ------------

   procedure Reload (W : in out Token_Writer; M : Token_Buffer_Meta) is
   begin
      W := (W with delta Iop => M.Wi);
   end Reload;

   procedure Reload (R : in out Token_Reader; M : Token_Buffer_Meta) is
   begin
      R := (R with delta Iop => M.Ri);
   end Reload;

   -----------------------
   -- Make_Simple_Token --
   -----------------------

   function Make_Simple_Token
     (Value_Major : Value_Major_Arg;
      Value_Minor : Value_Minor_Arg;
      Continued   : Continued_Arg;
      Length      : Length_Arg) return U64
   is
      T : constant U64 :=
        Interfaces.Shift_Left (U64 (Value_Major), Value_Major_Shift)
        or Interfaces.Shift_Left (U64 (Value_Minor), Value_Minor_Shift)
        or Interfaces.Shift_Left (U64 (Continued), Continued_Shift)
        or Interfaces.Shift_Left (U64 (Length), Length_Shift);
   begin
      --  One step per conjunct of the postcondition, so that each is a
      --  small goal.
      pragma Assert (Tokens.Length (T) = U64 (Length));
      pragma Assert (Tokens.Continued (T) = (Continued = 1));
      pragma Assert (Tokens.Value_Minor (T) = U64 (Value_Minor));

      --  Value_Major: bit 63 of T is 0 (Value_Major has 21 bits), so the
      --  arithmetic shift gives it back (a bit-vector fact), and its signed
      --  reading is the same number (an integer fact).
      pragma Assert (Interfaces.Shift_Right_Arithmetic (T, Value_Major_Shift)
                     = U64 (Value_Major));
      pragma Assert (Shift_Right_Signed (T, Value_Major_Shift) = To_Signed (U64 (Value_Major)));
      pragma Assert (To_Signed (U64 (Value_Major)) = I64 (Value_Major));
      pragma Assert (Tokens.Value_Major (T) = I64 (Value_Major));
      return T;
   end Make_Simple_Token;

   -------------------------
   -- Make_Extended_Token --
   -------------------------

   function Make_Extended_Token
     (Value_Extension : Value_Extension_Arg;
      Continued       : Continued_Arg;
      Length          : Length_Arg) return U64
   is
      T : constant U64 :=
        Interfaces.Shift_Left (not Value_Extension, Value_Extension_Shift)
        or Interfaces.Shift_Left (U64 (Continued), Continued_Shift)
        or Interfaces.Shift_Left (U64 (Length), Length_Shift);
   begin
      --  One step per conjunct of the postcondition, so that each is a
      --  small goal (no prover proved the Value_Extension one in a single
      --  step under every GNATprove release).
      pragma Assert (Tokens.Length (T) = U64 (Length));
      pragma Assert (Tokens.Continued (T) = (Continued = 1));
      pragma Assert (Tokens.Value_Major (T) < 0);

      --  Value_Extension: bits 63 .. 17 of not T are a 0 and then the 46
      --  bits of Value_Extension, so the arithmetic shift gives it back
      --  (a bit-vector fact), and its signed reading is the same number
      --  (an integer fact).
      pragma Assert (Interfaces.Shift_Right_Arithmetic (not T, Value_Extension_Shift)
                     = Value_Extension);
      pragma Assert (Shift_Right_Signed (not T, Value_Extension_Shift)
                     = To_Signed (Value_Extension));
      pragma Assert (To_Signed (Value_Extension) = I64 (Value_Extension));
      pragma Assert (Tokens.Value_Extension (T) = I64 (Value_Extension));
      return T;
   end Make_Extended_Token;

   -----------------------------
   -- Write_Simple_Token_Fast --
   -----------------------------

   procedure Write_Simple_Token_Fast
     (Data        : in out U64_Array;
      W           : in out Token_Writer;
      Value_Major : Value_Major_Arg;
      Value_Minor : Value_Minor_Arg;
      Continued   : Continued_Arg;
      Length      : Length_Arg)
   is
   begin
      Data (Data'First + W.Iop) := Make_Simple_Token (Value_Major, Value_Minor, Continued, Length);
      W := (W with delta Iop => W.Iop + 1);
   end Write_Simple_Token_Fast;

   -------------------------------
   -- Write_Extended_Token_Fast --
   -------------------------------

   procedure Write_Extended_Token_Fast
     (Data            : in out U64_Array;
      W               : in out Token_Writer;
      Value_Extension : Value_Extension_Arg;
      Continued       : Continued_Arg;
      Length          : Length_Arg)
   is
   begin
      Data (Data'First + W.Iop) := Make_Extended_Token (Value_Extension, Continued, Length);
      W := (W with delta Iop => W.Iop + 1);
   end Write_Extended_Token_Fast;

end Wuffs.Base.Tokens;
