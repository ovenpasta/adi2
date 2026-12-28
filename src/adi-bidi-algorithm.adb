--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Bidi.Algorithm with SPARK_Mode is

   --  What is asserted here is for GNATprove: checked as it runs, it
   --  would cost a paragraph's length at each character.
   pragma Assertion_Policy
     (Pre => Ignore, Post => Ignore, Assert => Ignore, Loop_Invariant => Ignore,
      Loop_Variant => Ignore, Ghost => Ignore);

   type Natural_Array is array (Positive range <>) of Natural;
   package Work with SPARK_Mode => Off is
      package Natural_Arrays is new Adi.Heap_Arrays (Natural, Natural_Array, 0);
   end Work;

   function Class_Of (Code : Code_Point) return Bidi_Class is
      Lo : Natural := Ranges'First;
      Hi : Natural := Ranges'Last;
   begin
      while Lo <= Hi loop
         pragma Loop_Invariant (Lo >= Ranges'First and then Hi <= Ranges'Last);
         pragma Loop_Variant (Decreases => Hi - Lo);
         declare
            Mid : constant Positive := (Lo + Hi) / 2;
         begin
            if Code < Ranges (Mid).First then
               Hi := Mid - 1;
            elsif Code > Ranges (Mid).Last then
               Lo := Mid + 1;
            else
               return Ranges (Mid).Class;
            end if;
         end;
      end loop;
      return L;
   end Class_Of;

   --  Code's entry in Brackets, 0 when it is no paired bracket.
   function Bracket_Of (Code : Code_Point) return Natural
   with Post => Bracket_Of'Result in 0 | Brackets'Range
   is
      Lo : Natural := Brackets'First;
      Hi : Natural := Brackets'Last;
   begin
      while Lo <= Hi loop
         pragma Loop_Invariant (Lo >= Brackets'First and then Hi <= Brackets'Last);
         pragma Loop_Variant (Decreases => Hi - Lo);
         declare
            Mid : constant Positive := (Lo + Hi) / 2;
         begin
            if Code < Brackets (Mid).Code then
               Hi := Mid - 1;
            elsif Code > Brackets (Mid).Code then
               Lo := Mid + 1;
            else
               return Mid;
            end if;
         end;
      end loop;
      return 0;
   end Bracket_Of;

   function Is_Isolate_Initiator (C : Bidi_Class) return Boolean is
     (C in LRI | RLI | FSI);

   --  A neutral or isolate formatting character (NI).
   function Is_NI (C : Bidi_Class) return Boolean is
     (C in B | S | WS | ON | LRI | RLI | FSI | PDI);

   --  L or R as a level's direction.
   function Direction_Of (Lv : Natural) return Bidi_Class is
     (if Lv mod 2 = 1 then R else L);

   --  The direction a resolved type gives a neutral: numbers count as R.
   function Strong_Of (C : Bidi_Class) return Bidi_Class is
     (case C is
         when L               => L,
         when R | AL | EN | AN => R,
         when others           => ON);

   --  The least odd and the least even level above Lv.
   function Next_Odd (Lv : Level) return Natural is
     (if Lv mod 2 = 1 then Lv + 2 else Lv + 1);
   function Next_Even (Lv : Level) return Natural is
     (if Lv mod 2 = 0 then Lv + 2 else Lv + 1);

   ---------------------------------------------------------------------------
   --  What the steps of a paragraph hand each other, for GNATprove.
   ---------------------------------------------------------------------------

   --  A is indexed as Orig; A holds Count entries from 1.
   function Covers (Orig : Class_Array; A : Natural_Array) return Boolean is
     (A'First = Orig'First and then A'Last = Orig'Last);
   function Holds (A : Natural_Array; Count : Natural) return Boolean is
     (A'First = 1 and then A'Last >= Count);

   --  BD9 as Match holds it: an initiator's PDI is after it, a PDI's
   --  initiator before it.
   function Matched (Orig : Class_Array; Match : Natural_Array) return Boolean is
     (for all J in Orig'Range =>
        (if Match (J) /= 0 then
           (if Is_Isolate_Initiator (Orig (J)) then Match (J) in J + 1 .. Orig'Last
            else Orig (J) = PDI and then Match (J) in Orig'First .. J - 1
                 and then Is_Isolate_Initiator (Orig (Match (J))))))
   with Ghost, Pre => Covers (Orig, Match) and then Orig'Last < Positive'Last;

   --  X9 as K and Pos_In_K hold it.
   function Kept
     (Orig     : Class_Array;
      K        : Natural_Array;
      K_Len    : Natural;
      Pos_In_K : Natural_Array) return Boolean
   is
     (K_Len <= Orig'Length
      and then (for all J in 1 .. K_Len =>
                  K (J) in Orig'Range and then Pos_In_K (K (J)) = J)
      and then (for all A in 1 .. K_Len =>
                  (for all B in 1 .. K_Len => (if A < B then K (A) < K (B))))
      and then (for all X in Orig'Range =>
                  (if not Is_Removed (Orig (X)) then
                     Pos_In_K (X) in 1 .. K_Len and then K (Pos_In_K (X)) = X)))
   with Ghost, Pre => Holds (K, Orig'Length) and then Covers (Orig, Pos_In_K);

   --  X10 as the level runs hold it: they follow each other over
   --  K (1 .. K_Len), and Run_Of names each character's.
   function Runs_Tile
     (K         : Natural_Array;
      K_Len     : Positive;
      Run_Start : Natural_Array;
      Run_End   : Natural_Array;
      Runs      : Natural;
      Run_Of    : Natural_Array) return Boolean
   is
     (Runs in 1 .. K_Len
      and then Run_Start (1) = 1 and then Run_End (Runs) = K_Len
      and then (for all R in 1 .. Runs =>
                  Run_Start (R) in 1 .. K_Len and then Run_End (R) in Run_Start (R) .. K_Len)
      and then (for all R in 2 .. Runs => Run_Start (R) - 1 = Run_End (R - 1))
      and then (for all A in 1 .. Runs =>
                  (for all B in 1 .. Runs => (if A < B then Run_End (A) < Run_Start (B))))
      and then (for all J in 1 .. K_Len =>
                  Run_Of (K (J)) in 1 .. Runs
                  and then J in Run_Start (Run_Of (K (J))) .. Run_End (Run_Of (K (J)))))
   with Ghost,
        Pre => Holds (K, K_Len) and then Holds (Run_Start, K_Len) and then Holds (Run_End, K_Len)
               and then (for all J in 1 .. K_Len => K (J) in Run_Of'Range);

   --  S is a sequence of characters of T.
   function Names (S : Natural_Array; T : Class_Array) return Boolean is
     (S'First >= 1 and then S'Last >= S'First and then S'Last < Positive'Last
      and then (for all I in S'Range => S (I) in T'Range))
   with Ghost;

   --  P2, P3 over From .. To: 1 when its first strong character is R
   --  or AL, 0 when L, Default with none. Isolates are passed over:
   --  each is visited from its own initiator only, so every FSI of
   --  the paragraph scanning its own content costs the paragraph's
   --  length in all.
   function First_Strong_Level
     (Orig     : Class_Array;
      Match    : Natural_Array;
      From, To : Integer;
      Default  : Level) return Level
   with Pre => Covers (Orig, Match) and then Orig'Last < Positive'Last
               and then From >= Orig'First and then To <= Orig'Last
               and then Matched (Orig, Match),
        Post => First_Strong_Level'Result in 0 | 1 | Default
   is
      I : Integer := From;
   begin
      while I <= To loop
         pragma Loop_Invariant (I >= From);
         pragma Loop_Variant (Increases => I);
         case Orig (I) is
            when L =>
               return 0;
            when R | AL =>
               return 1;
            when LRI | RLI | FSI =>
               if Match (I) = 0 then
                  return Default;
               end if;
               I := Match (I);
            when others =>
               null;
         end case;
         I := I + 1;
      end loop;
      return Default;
   end First_Strong_Level;

   --  BD9: in Match, an isolate initiator's matching PDI and a PDI's
   --  initiator. Stack is as long as Orig.
   procedure Match_Isolates
     (Orig  : Class_Array;
      Match : in out Natural_Array;
      Stack : in out Natural_Array)
   with Pre  => Covers (Orig, Match) and then Orig'Last < Positive'Last
                and then Holds (Stack, Orig'Length)
                and then (for all J in Match'Range => Match (J) = 0),
        Post => Matched (Orig, Match)
   is
      Top : Natural := 0;
   begin
      for I in Orig'Range loop
         if Is_Isolate_Initiator (Orig (I)) then
            Top := Top + 1;
            Stack (Top) := I;
         elsif Orig (I) = PDI and then Top > 0 then
            Match (I) := Stack (Top);
            Match (Stack (Top)) := I;
            Top := Top - 1;
         end if;
         pragma Loop_Invariant
           (Top <= I - Orig'First + 1
            and then (for all J in 1 .. Top =>
                        Stack (J) in Orig'First .. I
                        and then Is_Isolate_Initiator (Orig (Stack (J))))
            and then Matched (Orig, Match));
      end loop;
   end Match_Isolates;

   --  X1 to X8: the explicit levels, and in T the types overrides give.
   procedure Explicit_Levels
     (Orig   : Class_Array;
      Match  : Natural_Array;
      Para   : Level;
      T      : in out Class_Array;
      Levels : in out Level_Array)
   with Pre  => Covers (Orig, Match) and then Orig'Last < Positive'Last
                and then T'First = Orig'First and then T'Last = Orig'Last
                and then Levels'First = Orig'First and then Levels'Last = Orig'Last
                and then Matched (Orig, Match) and then Para <= 1
                and then (for all X in Levels'Range => Levels (X) <= Max_Depth),
        Post => (for all X in Levels'Range => Levels (X) <= Max_Depth)
   is
      type Override_Status is (Neutral, Override_L, Override_R);
      type Status_Entry is record
         Lv       : Level := 0;
         Override : Override_Status := Neutral;
         Isolate  : Boolean := False;
      end record;
      Stack : array (1 .. Max_Depth + 2) of Status_Entry;
      --  The isolate entries at or below each entry.
      Isolates : array (1 .. Max_Depth + 2) of Natural := [others => 0] with Ghost;
      Depth : Positive := 1;
      Overflow_Isolates   : Natural := 0;
      Overflow_Embeddings : Natural := 0;
      Valid_Isolates      : Natural := 0;

      procedure Push (Lv : Natural; Override : Override_Status; Isolate : Boolean) is
      begin
         Depth := Depth + 1;
         Stack (Depth) := (Lv, Override, Isolate);
         Isolates (Depth) := Isolates (Depth - 1) + (if Isolate then 1 else 0);
      end Push;

      --  X6 and X5a-c: the type a character takes from the override
      --  status of the last entry.
      procedure Apply_Override (I : Positive) is
      begin
         case Stack (Depth).Override is
            when Override_L => T (I) := L;
            when Override_R => T (I) := R;
            when Neutral    => null;
         end case;
      end Apply_Override;
   begin
      Stack (1) := (Para, Neutral, False);
      for I in Orig'Range loop
         pragma Loop_Invariant
           (Depth <= Max_Depth + 1
            and then (for all D in 1 .. Depth => Stack (D).Lv in D - 1 .. Max_Depth)
            and then not Stack (1).Isolate and then Isolates (1) = 0
            and then (for all D in 2 .. Depth =>
                        Isolates (D) =
                          Isolates (D - 1) + (if Stack (D).Isolate then 1 else 0))
            and then (for all D in 1 .. Depth => Isolates (D) < D)
            and then Valid_Isolates = Isolates (Depth)
            and then Overflow_Isolates <= I - Orig'First
            and then Overflow_Embeddings <= I - Orig'First
            and then (for all X in Levels'Range => Levels (X) <= Max_Depth));
         case Orig (I) is
            when RLE | LRE | RLO | LRO =>
               Levels (I) := Stack (Depth).Lv;
               declare
                  New_Lv : constant Natural :=
                    (if Orig (I) in RLE | RLO then Next_Odd (Stack (Depth).Lv)
                     else Next_Even (Stack (Depth).Lv));
               begin
                  if New_Lv <= Max_Depth
                    and then Overflow_Isolates = 0 and then Overflow_Embeddings = 0
                  then
                     Push (New_Lv,
                           (case Orig (I) is
                               when RLO    => Override_R,
                               when LRO    => Override_L,
                               when others => Neutral),
                           False);
                  elsif Overflow_Isolates = 0 then
                     Overflow_Embeddings := Overflow_Embeddings + 1;
                  end if;
               end;

            when RLI | LRI | FSI =>
               Levels (I) := Stack (Depth).Lv;
               Apply_Override (I);
               declare
                  To_RTL : constant Boolean :=
                    Orig (I) = RLI
                    or else (Orig (I) = FSI
                             and then First_Strong_Level
                         (Orig, Match, I + 1,
                          (if Match (I) /= 0 then Match (I) - 1 else Orig'Last), 0) = 1);
                  New_Lv : constant Natural :=
                    (if To_RTL then Next_Odd (Stack (Depth).Lv)
                     else Next_Even (Stack (Depth).Lv));
               begin
                  if New_Lv <= Max_Depth
                    and then Overflow_Isolates = 0 and then Overflow_Embeddings = 0
                  then
                     Valid_Isolates := Valid_Isolates + 1;
                     Push (New_Lv, Neutral, True);
                  else
                     Overflow_Isolates := Overflow_Isolates + 1;
                  end if;
               end;

            when PDI =>
               if Overflow_Isolates > 0 then
                  Overflow_Isolates := Overflow_Isolates - 1;
               elsif Valid_Isolates > 0 then
                  Overflow_Embeddings := 0;
                  while not Stack (Depth).Isolate loop
                     pragma Loop_Invariant
                       (Depth <= Depth'Loop_Entry
                        and then Isolates (Depth) = Valid_Isolates);
                     pragma Loop_Variant (Decreases => Depth);
                     Depth := Depth - 1;
                  end loop;
                  Depth := Depth - 1;
                  Valid_Isolates := Valid_Isolates - 1;
               end if;
               Levels (I) := Stack (Depth).Lv;
               Apply_Override (I);

            when PDF =>
               if Overflow_Isolates > 0 then
                  null;
               elsif Overflow_Embeddings > 0 then
                  Overflow_Embeddings := Overflow_Embeddings - 1;
               elsif not Stack (Depth).Isolate and then Depth >= 2 then
                  Depth := Depth - 1;
               end if;
               Levels (I) := Stack (Depth).Lv;

            when B =>
               Levels (I) := Para;

            when BN =>
               Levels (I) := Stack (Depth).Lv;

            when others =>
               Levels (I) := Stack (Depth).Lv;
               Apply_Override (I);
         end case;
      end loop;
   end Explicit_Levels;

   --  X9: in K (1 .. K_Len) the characters kept, in order; in Pos_In_K
   --  each kept one's place among them.
   procedure Keep_Characters
     (Orig     : Class_Array;
      K        : in out Natural_Array;
      K_Len    : out Natural;
      Pos_In_K : in out Natural_Array)
   with Pre  => Holds (K, Orig'Length) and then Covers (Orig, Pos_In_K)
                and then Orig'Last < Positive'Last,
        Post => Kept (Orig, K, K_Len, Pos_In_K)
   is
   begin
      K_Len := 0;
      for I in Orig'Range loop
         if not Is_Removed (Orig (I)) then
            K_Len := K_Len + 1;
            K (K_Len) := I;
            Pos_In_K (I) := K_Len;
         end if;
         pragma Loop_Invariant
           (K_Len <= I - Orig'First + 1
            and then (for all J in 1 .. K_Len =>
                        K (J) in Orig'First .. I and then Pos_In_K (K (J)) = J)
            and then (for all A in 1 .. K_Len =>
                        (for all B in 1 .. K_Len => (if A < B then K (A) < K (B))))
            and then (for all X in Orig'First .. I =>
                        (if not Is_Removed (Orig (X)) then
                           Pos_In_K (X) in 1 .. K_Len and then K (Pos_In_K (X)) = X)));
      end loop;
   end Keep_Characters;

   --  X10: the level runs of the characters kept, Runs of them, and in
   --  Run_Of each character's. Emb takes the explicit levels, which sos
   --  and eos read while the implicit ones are written over Levels.
   procedure Level_Runs
     (K         : Natural_Array;
      K_Len     : Natural;
      Levels    : Level_Array;
      Emb       : in out Natural_Array;
      Run_Start : in out Natural_Array;
      Run_End   : in out Natural_Array;
      Runs      : out Natural;
      Run_Of    : in out Natural_Array)
   with Pre  => K_Len >= 1 and then Holds (K, K_Len)
                and then Holds (Run_Start, K_Len) and then Holds (Run_End, K_Len)
                and then Emb'First = Levels'First and then Emb'Last = Levels'Last
                and then Run_Of'First = Levels'First and then Run_Of'Last = Levels'Last
                and then (for all J in 1 .. K_Len => K (J) in Levels'Range)
                and then (for all A in 1 .. K_Len =>
                            (for all B in 1 .. K_Len => (if A < B then K (A) < K (B))))
                and then (for all X in Emb'Range => Emb (X) <= Max_Depth)
                and then (for all X in Levels'Range => Levels (X) <= Max_Depth),
        Post => Runs_Tile (K, K_Len, Run_Start, Run_End, Runs, Run_Of)
                and then (for all X in Emb'Range => Emb (X) <= Max_Depth)
   is
   begin
      Runs := 0;
      for J in 1 .. K_Len loop
         Emb (K (J)) := Levels (K (J));
         pragma Loop_Invariant (for all X in Emb'Range => Emb (X) <= Max_Depth);
      end loop;
      for J in 1 .. K_Len loop
         if J = 1 or else Emb (K (J)) /= Emb (K (J - 1)) then
            Runs := Runs + 1;
            Run_Start (Runs) := J;
         end if;
         Run_End (Runs) := J;
         Run_Of (K (J)) := Runs;
         pragma Loop_Invariant
           (Runs in 1 .. J
            and then Run_Start (1) = 1 and then Run_End (Runs) = J
            and then (for all R in 1 .. Runs =>
                        Run_Start (R) in 1 .. J and then Run_End (R) in Run_Start (R) .. J)
            and then (for all R in 2 .. Runs => Run_Start (R) - 1 = Run_End (R - 1))
            and then (for all A in 1 .. Runs =>
                        (for all B in 1 .. Runs => (if A < B then Run_End (A) < Run_Start (B))))
            and then (for all X in 1 .. J =>
                        Run_Of (K (X)) in 1 .. Runs
                        and then X in Run_Start (Run_Of (K (X))) .. Run_End (Run_Of (K (X)))));
      end loop;
   end Level_Runs;

   --  The sum of A (1 .. N), and what it takes to follow it.
   function Sum_To (A : Natural_Array; N : Natural) return Long_Long_Integer is
     (if N = 0 then 0 else Sum_To (A, N - 1) + Long_Long_Integer (A (N)))
   with Ghost,
        Pre  => Holds (A, N),
        Post => Sum_To'Result in 0 .. Long_Long_Integer (N) * Long_Long_Integer (Natural'Last),
        Subprogram_Variant => (Decreases => N);

   procedure Sum_Of_Zeros (A : Natural_Array; N : Natural)
   with Ghost,
        Pre  => Holds (A, N) and then (for all X in 1 .. N => A (X) = 0),
        Post => Sum_To (A, N) = 0,
        Subprogram_Variant => (Decreases => N)
   is
   begin
      if N > 0 then
         Sum_Of_Zeros (A, N - 1);
      end if;
   end Sum_Of_Zeros;

   procedure Sum_Of_Same (A, B : Natural_Array; N : Natural)
   with Ghost,
        Pre  => Holds (A, N) and then Holds (B, N)
                and then (for all X in 1 .. N => A (X) = B (X)),
        Post => Sum_To (A, N) = Sum_To (B, N),
        Subprogram_Variant => (Decreases => N)
   is
   begin
      if N > 0 then
         Sum_Of_Same (A, B, N - 1);
      end if;
   end Sum_Of_Same;

   --  B is A with D more at I.
   procedure Sum_Of_More (A, B : Natural_Array; N : Natural; I : Positive; D : Natural)
   with Ghost,
        Pre  => Holds (A, N) and then Holds (B, N) and then I <= N
                and then (for all X in 1 .. N => (if X /= I then A (X) = B (X)))
                and then B (I) >= A (I) and then B (I) - A (I) = D,
        Post => Sum_To (B, N) = Sum_To (A, N) + Long_Long_Integer (D),
        Subprogram_Variant => (Decreases => N)
   is
   begin
      if N > I then
         Sum_Of_More (A, B, N - 1, I, D);
      else
         Sum_Of_Same (A, B, N - 1);
      end if;
   end Sum_Of_More;

   procedure Sum_Grows (A : Natural_Array; M, N : Natural)
   with Ghost,
        Pre  => Holds (A, N) and then M <= N,
        Post => Sum_To (A, M) <= Sum_To (A, N),
        Subprogram_Variant => (Decreases => N)
   is
   begin
      if M < N then
         Sum_Grows (A, M, N - 1);
      end if;
   end Sum_Grows;

   --  BD13: the isolating run sequence of each level run, Seqs of them;
   --  then the characters of each sequence, in order: those of sequence
   --  S are Chars (Seq_Off (S) + 1 .. Seq_Off (S) + Seq_Len (S)).
   procedure Run_Sequences
     (Orig      : Class_Array;
      Match     : Natural_Array;
      K         : Natural_Array;
      K_Len     : Positive;
      Pos_In_K  : Natural_Array;
      Run_Of    : Natural_Array;
      Run_Start : Natural_Array;
      Run_End   : Natural_Array;
      Runs      : Natural;
      Seq_Of    : in out Natural_Array;
      Seqs      : out Natural;
      Seq_Len   : in out Natural_Array;
      Seq_Off   : in out Natural_Array;
      Fill      : in out Natural_Array;
      Chars     : in out Natural_Array)
   with Pre  => Covers (Orig, Match) and then Orig'Last < Positive'Last
                and then Covers (Orig, Pos_In_K) and then Covers (Orig, Run_Of)
                and then Holds (K, Orig'Length) and then K_Len <= Orig'Length
                and then Holds (Run_Start, K_Len) and then Holds (Run_End, K_Len)
                and then Holds (Seq_Of, K_Len) and then Holds (Seq_Len, K_Len)
                and then Holds (Seq_Off, K_Len) and then Holds (Fill, K_Len)
                and then Holds (Chars, K_Len)
                and then Matched (Orig, Match)
                and then Kept (Orig, K, K_Len, Pos_In_K)
                and then Runs_Tile (K, K_Len, Run_Start, Run_End, Runs, Run_Of)
                and then (for all X in 1 .. K_Len => Seq_Len (X) = 0),
        Post => Seqs in 1 .. K_Len
                and then (for all X in 1 .. Seqs =>
                            Seq_Len (X) >= 1 and then Seq_Off (X) <= K_Len - Seq_Len (X))
                and then (for all X in 1 .. K_Len =>
                            Chars (X) in Orig'Range
                            and then Pos_In_K (Chars (X)) in 1 .. K_Len)
   is
      --  Where each run's characters start within its sequence.
      Run_Off : Natural_Array (1 .. Runs) := [others => 0] with Ghost;
      --  Seq_Len before a run is added to it.
      Before  : Natural_Array := Seq_Len with Ghost;
      Next    : Natural := 0;
   begin
      Seqs := 0;
      Sum_Of_Zeros (Seq_Len, K_Len);
      for R_Index in 1 .. Runs loop
         declare
            First_C : constant Positive := K (Run_Start (R_Index));
            Opener  : constant Natural :=
              (if Orig (First_C) = PDI then Match (First_C) else 0);
         begin
            Before := Seq_Len;
            pragma Assert
              (if Opener /= 0 then
                 Pos_In_K (Opener) in 1 .. K_Len
                 and then K (Pos_In_K (Opener)) = Opener
                 and then Pos_In_K (Opener) < Run_Start (R_Index));
            pragma Assert (if Opener /= 0 then Run_Of (Opener) in 1 .. R_Index - 1);
            if Opener /= 0
              and then Pos_In_K (Opener) = Run_End (Run_Of (Opener))
            then
               Seq_Of (R_Index) := Seq_Of (Run_Of (Opener));
            else
               Seqs := Seqs + 1;
               Seq_Of (R_Index) := Seqs;
            end if;
            Run_Off (R_Index) := Seq_Len (Seq_Of (R_Index));
            Seq_Len (Seq_Of (R_Index)) :=
              Seq_Len (Seq_Of (R_Index)) + (Run_End (R_Index) - Run_Start (R_Index) + 1);
            Sum_Of_More
              (Before, Seq_Len, K_Len, Seq_Of (R_Index),
               Run_End (R_Index) - Run_Start (R_Index) + 1);
         end;
         pragma Loop_Invariant
           (Seqs in 1 .. R_Index
            and then (for all X in 1 .. R_Index => Seq_Of (X) in 1 .. Seqs)
            and then (for all X in 1 .. Seqs => Seq_Len (X) >= 1)
            and then (for all X in 1 .. K_Len => Seq_Len (X) <= Run_End (R_Index))
            and then Sum_To (Seq_Len, K_Len) = Long_Long_Integer (Run_End (R_Index))
            and then (for all X in 1 .. R_Index =>
                        Run_Off (X) <= Seq_Len (Seq_Of (X)) - (Run_End (X) - Run_Start (X) + 1))
            and then (for all A in 1 .. R_Index =>
                        (for all B in 1 .. R_Index =>
                           (if A < B and then Seq_Of (A) = Seq_Of (B) then
                              Run_Off (A) + (Run_End (A) - Run_Start (A) + 1) <= Run_Off (B)))));
      end loop;

      for S_Index in 1 .. Seqs loop
         Sum_Grows (Seq_Len, S_Index, K_Len);
         Seq_Off (S_Index) := Next;
         Fill (S_Index) := Next;
         Next := Next + Seq_Len (S_Index);
         pragma Loop_Invariant
           (Long_Long_Integer (Next) = Sum_To (Seq_Len, S_Index)
            and then Next <= K_Len
            and then (for all X in 1 .. S_Index =>
                        Fill (X) = Seq_Off (X) and then Seq_Off (X) <= Next - Seq_Len (X)));
      end loop;

      --  Every entry names a character kept, whatever the loop below
      --  leaves of it.
      Chars (1 .. K_Len) := K (1 .. K_Len);
      for R_Index in 1 .. Runs loop
         pragma Loop_Invariant
           ((for all X in 1 .. Seqs =>
               Fill (X) in Seq_Off (X) .. Seq_Off (X) + Seq_Len (X))
            and then (for all X in R_Index .. Runs =>
                        Fill (Seq_Of (X)) - Seq_Off (Seq_Of (X)) <= Run_Off (X))
            and then (for all X in 1 .. K_Len =>
                        Chars (X) in Orig'Range
                        and then Pos_In_K (Chars (X)) in 1 .. K_Len));
         for J in Run_Start (R_Index) .. Run_End (R_Index) loop
            Fill (Seq_Of (R_Index)) := Fill (Seq_Of (R_Index)) + 1;
            Chars (Fill (Seq_Of (R_Index))) := K (J);
            pragma Loop_Invariant
              (Fill (Seq_Of (R_Index)) =
                 Fill'Loop_Entry (Seq_Of (R_Index)) + (J - Run_Start (R_Index) + 1)
               and then (for all X in 1 .. K_Len =>
                           (if X /= Seq_Of (R_Index) then Fill (X) = Fill'Loop_Entry (X)))
               and then (for all X in 1 .. K_Len =>
                           Chars (X) in Orig'Range
                           and then Pos_In_K (Chars (X)) in 1 .. K_Len));
         end loop;
      end loop;
   end Run_Sequences;

   --  W1 to W7 over the sequence S, whose sos is Sos.
   procedure Weak_Types
     (S   : Natural_Array;
      Sos : Bidi_Class;
      T   : in out Class_Array)
   with Pre => Names (S, T)
   is
      M  : constant Positive := S'Last;
      SF : constant Positive := S'First;
   begin
      --  W1.
      for I in S'Range loop
         if T (S (I)) = NSM then
            if I = SF then
               T (S (I)) := Sos;
            elsif T (S (I - 1)) in LRI | RLI | FSI | PDI then
               T (S (I)) := ON;
            else
               T (S (I)) := T (S (I - 1));
            end if;
         end if;
      end loop;

      --  W2, W3.
      declare
         Strong : Bidi_Class := Sos;
      begin
         for I in S'Range loop
            case T (S (I)) is
               when L | R | AL =>
                  Strong := T (S (I));
               when EN =>
                  if Strong = AL then
                     T (S (I)) := AN;
                  end if;
               when others =>
                  null;
            end case;
         end loop;
         for I in S'Range loop
            if T (S (I)) = AL then
               T (S (I)) := R;
            end if;
         end loop;
      end;

      --  W4.
      for I in SF + 1 .. M - 1 loop
         declare
            Before : constant Bidi_Class := T (S (I - 1));
            After  : constant Bidi_Class := T (S (I + 1));
         begin
            if T (S (I)) = ES and then Before = EN and then After = EN then
               T (S (I)) := EN;
            elsif T (S (I)) = CS and then Before = After
              and then Before in EN | AN
            then
               T (S (I)) := Before;
            end if;
         end;
      end loop;

      --  W5.
      declare
         I : Natural := SF;
      begin
         while I <= M loop
            pragma Loop_Invariant (I >= SF);
            pragma Loop_Variant (Increases => I);
            if T (S (I)) = ET then
               declare
                  J : Natural := I;
               begin
                  while J < M and then T (S (J + 1)) = ET loop
                     pragma Loop_Invariant (J >= I);
                     pragma Loop_Variant (Increases => J);
                     J := J + 1;
                  end loop;
                  if (I > SF and then T (S (I - 1)) = EN)
                    or else (J < M and then T (S (J + 1)) = EN)
                  then
                     for X in I .. J loop
                        T (S (X)) := EN;
                     end loop;
                  end if;
                  I := J + 1;
               end;
            else
               I := I + 1;
            end if;
         end loop;
      end;

      --  W6, W7.
      declare
         Strong : Bidi_Class := Sos;
      begin
         for I in S'Range loop
            case T (S (I)) is
               when ES | ET | CS =>
                  T (S (I)) := ON;
               when L | R =>
                  Strong := T (S (I));
               when EN =>
                  if Strong = L then
                     T (S (I)) := L;
                  end if;
               when others =>
                  null;
            end case;
         end loop;
      end;
   end Weak_Types;

   --  N0 over the sequence S: bracket pairs (BD16), then each resolved
   --  in the order of its opening bracket. Pair_Open and Pair_Close hold
   --  an entry for each character of S.
   procedure Bracket_Pairs
     (Orig       : Class_Array;
      Codes      : Code_Array;
      S          : Natural_Array;
      Sos, E_Dir : Bidi_Class;
      T          : in out Class_Array;
      Pair_Open  : in out Natural_Array;
      Pair_Close : in out Natural_Array)
   with Pre => Names (S, T)
               and then Orig'First = T'First and then Orig'Last = T'Last
               and then Codes'First = T'First and then Codes'Last = T'Last
               and then Holds (Pair_Open, S'Length) and then Holds (Pair_Close, S'Length)
   is
      M  : constant Positive := S'Last;
      SF : constant Positive := S'First;
      type Opener is record
         Key  : Code_Point := 0;
         Slot : Positive := 1;
      end record;
      Openers : array (1 .. Max_Bracket_Depth) of Opener;
      Top     : Natural := 0;
      Pairs   : Natural := 0;
   begin
      Scan :
      for I in S'Range loop
         pragma Loop_Invariant
           (Pairs <= I - SF and then Top <= Max_Bracket_Depth
            and then (for all P in 1 .. Pairs =>
                        Pair_Open (P) in SF .. I - 1
                        and then Pair_Close (P) in 0 | Pair_Open (P) + 1 .. M)
            and then (for all D in 1 .. Top => Openers (D).Slot in 1 .. Pairs));
         if T (S (I)) = ON then
            declare
               Br : constant Natural := Bracket_Of (Codes (S (I)));
            begin
               if Br = 0 then
                  null;
               elsif Brackets (Br).Opening then
                  exit Scan when Top = Max_Bracket_Depth;
                  Pairs := Pairs + 1;
                  Pair_Open (Pairs) := I;
                  Pair_Close (Pairs) := 0;
                  Top := Top + 1;
                  Openers (Top) := (Brackets (Br).Key, Pairs);
               else
                  for D in reverse 1 .. Top loop
                     pragma Loop_Invariant
                       (Top = Top'Loop_Entry
                        and then (for all P in 1 .. Pairs =>
                                    Pair_Open (P) in SF .. I - 1
                                    and then Pair_Close (P) in 0 | Pair_Open (P) + 1 .. M));
                     if Openers (D).Key = Brackets (Br).Key then
                        Pair_Close (Openers (D).Slot) := I;
                        Top := D - 1;
                        exit;
                     end if;
                  end loop;
               end if;
            end;
         end if;
      end loop Scan;

      declare
         --  The last strong type before Ctx_Pos, sos
         --  before the first, as N0 reads context.
         Ctx_Pos    : Natural := SF - 1;
         Ctx_Strong : Bidi_Class := Sos;

         procedure Set_Pair (Pos : Positive; Dir : Bidi_Class)
         with Pre => Names (S, T) and then Pos in SF .. M
                     and then Orig'First = T'First and then Orig'Last = T'Last
         is
            J : Natural := Pos + 1;
         begin
            T (S (Pos)) := Dir;
            while J <= M and then Orig (S (J)) = NSM loop
               pragma Loop_Invariant (J > Pos);
               pragma Loop_Variant (Increases => J);
               T (S (J)) := Dir;
               J := J + 1;
            end loop;
         end Set_Pair;
      begin
         for P in 1 .. Pairs loop
            pragma Loop_Invariant (Ctx_Pos in SF - 1 .. M);
            if Pair_Close (P) /= 0 then
               declare
                  O        : constant Positive := Pair_Open (P);
                  C        : constant Positive := Pair_Close (P);
                  Same     : Boolean := False;
                  Opposite : Boolean := False;
                  Dir      : Bidi_Class := ON;
               begin
                  for I in O + 1 .. C - 1 loop
                     declare
                        St : constant Bidi_Class := Strong_Of (T (S (I)));
                     begin
                        if St = E_Dir then
                           Same := True;
                           exit;
                        elsif St /= ON then
                           Opposite := True;
                        end if;
                     end;
                  end loop;
                  if Same then
                     Dir := E_Dir;
                  elsif Opposite then
                     while Ctx_Pos < O - 1 loop
                        pragma Loop_Invariant (Ctx_Pos >= SF - 1);
                        pragma Loop_Variant (Increases => Ctx_Pos);
                        Ctx_Pos := Ctx_Pos + 1;
                        if Strong_Of (T (S (Ctx_Pos))) /= ON then
                           Ctx_Strong := Strong_Of (T (S (Ctx_Pos)));
                        end if;
                     end loop;
                     Dir := (if Ctx_Strong /= E_Dir then Ctx_Strong else E_Dir);
                  end if;
                  if Dir /= ON then
                     Set_Pair (O, Dir);
                     Set_Pair (C, Dir);
                  end if;
               end;
            end if;
         end loop;
      end;
   end Bracket_Pairs;

   --  N1, N2 over the sequence S.
   procedure Neutral_Types
     (S               : Natural_Array;
      Sos, Eos, E_Dir : Bidi_Class;
      T               : in out Class_Array)
   with Pre => Names (S, T)
   is
      M  : constant Positive := S'Last;
      SF : constant Positive := S'First;
      I : Natural := SF;
   begin
      while I <= M loop
         pragma Loop_Invariant (I >= SF);
         pragma Loop_Variant (Increases => I);
         if Is_NI (T (S (I))) then
            declare
               J      : Natural := I;
               Before : Bidi_Class;
               After  : Bidi_Class;
            begin
               while J < M and then Is_NI (T (S (J + 1))) loop
                  pragma Loop_Invariant (J >= I);
                  pragma Loop_Variant (Increases => J);
                  J := J + 1;
               end loop;
               Before := (if I = SF then Sos else Strong_Of (T (S (I - 1))));
               After := (if J = M then Eos else Strong_Of (T (S (J + 1))));
               for X in I .. J loop
                  T (S (X)) := (if Before = After then Before else E_Dir);
               end loop;
               I := J + 1;
            end;
         else
            I := I + 1;
         end if;
      end loop;
   end Neutral_Types;

   --  I1, I2 over the sequence S, whose level is Lv.
   procedure Implicit_Levels
     (S      : Natural_Array;
      Lv     : Level;
      T      : Class_Array;
      Levels : in out Level_Array)
   with Pre => Names (S, T) and then Lv <= Max_Depth
               and then Levels'First = T'First and then Levels'Last = T'Last
   is
   begin
      for I in S'Range loop
         declare
            C : constant Positive := S (I);
         begin
            if Lv mod 2 = 0 then
               if T (C) = R then
                  Levels (C) := Lv + 1;
               elsif T (C) in AN | EN then
                  Levels (C) := Lv + 2;
               end if;
            elsif T (C) in L | EN | AN then
               Levels (C) := Lv + 1;
            end if;
         end;
      end loop;
   end Implicit_Levels;

   --  W1 to I2 over one isolating run sequence, S its characters.
   procedure Resolve_Sequence
     (Orig       : Class_Array;
      Has_Codes  : Boolean;
      Codes      : Code_Array;
      S          : Natural_Array;
      K          : Natural_Array;
      K_Len      : Natural;
      Pos_In_K   : Natural_Array;
      Emb        : Natural_Array;
      Para       : Level;
      T          : in out Class_Array;
      Levels     : in out Level_Array;
      Pair_Open  : in out Natural_Array;
      Pair_Close : in out Natural_Array)
   with Pre => Names (S, T)
               and then Orig'First = T'First and then Orig'Last = T'Last
               and then Levels'First = T'First and then Levels'Last = T'Last
               and then (if Has_Codes then
                           Codes'First = T'First and then Codes'Last = T'Last)
               and then Covers (Orig, Pos_In_K) and then Covers (Orig, Emb)
               and then Holds (K, K_Len)
               and then (for all J in 1 .. K_Len => K (J) in Orig'Range)
               and then (for all I in S'Range => Pos_In_K (S (I)) in 1 .. K_Len)
               and then (for all X in Emb'Range => Emb (X) <= Max_Depth)
               and then Holds (Pair_Open, S'Length) and then Holds (Pair_Close, S'Length)
   is
      M     : constant Positive := S'Last;
      SF    : constant Positive := S'First;
      Lv    : constant Level := Emb (S (SF));
      E_Dir : constant Bidi_Class := Direction_Of (Lv);
      Sos, Eos : Bidi_Class;
   begin
      declare
         P    : constant Positive := Pos_In_K (S (SF));
         Q    : constant Positive := Pos_In_K (S (M));
         Prev : constant Level := (if P > 1 then Emb (K (P - 1)) else Para);
         Next : constant Level :=
           (if Is_Isolate_Initiator (Orig (S (M))) or else Q = K_Len then Para
            else Emb (K (Q + 1)));
      begin
         Sos := Direction_Of (Natural'Max (Lv, Prev));
         Eos := Direction_Of (Natural'Max (Lv, Next));
      end;
      Weak_Types (S, Sos, T);
      if Has_Codes then
         Bracket_Pairs (Orig, Codes, S, Sos, E_Dir, T, Pair_Open, Pair_Close);
      end if;
      Neutral_Types (S, Sos, Eos, E_Dir, T);
      Implicit_Levels (S, Lv, T, Levels);
   end Resolve_Sequence;

   --  What Resolve_In asks of its caller is checked as it runs: the
   --  caller is outside SPARK.
   pragma Assertion_Policy (Pre => Check);

   --  One paragraph, B at most as its last character. Has_Codes: Codes
   --  holds its code points, indexed as Orig, for bracket pairs. The
   --  arrays after Para are its working storage: T to Emb indexed as
   --  Orig, the others from 1 and as long, all the numbers zero.
   procedure Resolve_In
     (Orig       : Class_Array;
      Has_Codes  : Boolean;
      Codes      : Code_Array;
      Direction  : Paragraph_Direction;
      Levels     : out Level_Array;
      Para       : out Level;
      T          : in out Class_Array;
      --  An isolate initiator's matching PDI and a PDI's initiator.
      Match      : in out Natural_Array;
      --  Each kept character's place among them and its level run.
      Pos_In_K   : in out Natural_Array;
      Run_Of     : in out Natural_Array;
      --  The explicit levels.
      Emb        : in out Natural_Array;
      --  BD9's open isolates; then where each sequence is filled to.
      Stack      : in out Natural_Array;
      --  The characters X9 keeps, in order.
      K          : in out Natural_Array;
      --  The level runs; then, the sequences made, the bracket pairs of
      --  one sequence, in the order of their opening brackets.
      Run_Start  : in out Natural_Array;
      Run_End    : in out Natural_Array;
      Seq_Of     : in out Natural_Array;
      Seq_Len    : in out Natural_Array;
      Seq_Off    : in out Natural_Array;
      Chars      : in out Natural_Array)
   with Pre => Orig'First > 0 and then Orig'Last < Positive'Last
               and then Levels'First = Orig'First and then Levels'Last = Orig'Last
               and then (if Has_Codes then
                           Codes'First = Orig'First and then Codes'Last = Orig'Last)
               and then T'First = Orig'First and then T'Last = Orig'Last
               and then Covers (Orig, Match) and then Covers (Orig, Pos_In_K)
               and then Covers (Orig, Run_Of) and then Covers (Orig, Emb)
               and then Holds (Stack, Orig'Length) and then Holds (K, Orig'Length)
               and then Holds (Run_Start, Orig'Length) and then Holds (Run_End, Orig'Length)
               and then Holds (Seq_Of, Orig'Length) and then Holds (Seq_Len, Orig'Length)
               and then Holds (Seq_Off, Orig'Length) and then Holds (Chars, Orig'Length)
               and then (for all X in Orig'Range => Match (X) = 0 and then Emb (X) = 0)
               and then (for all X in 1 .. Orig'Length => Seq_Len (X) = 0)
   is
      F     : constant Positive := Orig'First;
      Last  : constant Integer := Orig'Last;
      N     : constant Natural := Orig'Length;
      K_Len : Natural;
      Runs  : Natural;
      Seqs  : Natural;
   begin
      Levels := [others => 0];
      Para := 0;
      if N = 0 then
         return;
      end if;
      for I in Orig'Range loop
         T (I) := Orig (I);
      end loop;

      Match_Isolates (Orig, Match, Stack);
      Para :=
        (case Direction is
            when Given_LTR => 0,
            when Given_RTL => 1,
            when Auto      => First_Strong_Level (Orig, Match, F, Last, 0));
      Explicit_Levels (Orig, Match, Para, T, Levels);
      Keep_Characters (Orig, K, K_Len, Pos_In_K);

      if K_Len > 0 then
         Level_Runs (K, K_Len, Levels, Emb, Run_Start, Run_End, Runs, Run_Of);
         Run_Sequences
           (Orig, Match, K, K_Len, Pos_In_K, Run_Of, Run_Start, Run_End, Runs,
            Seq_Of, Seqs, Seq_Len, Seq_Off, Stack, Chars);
         for S_Index in 1 .. Seqs loop
            Resolve_Sequence
              (Orig, Has_Codes, Codes,
               Chars (Seq_Off (S_Index) + 1 .. Seq_Off (S_Index) + Seq_Len (S_Index)),
               K, K_Len, Pos_In_K, Emb, Para, T, Levels, Run_Start, Run_End);
         end loop;
      end if;

      --  What X9 removed takes the level before it.
      for I in Orig'Range loop
         if Is_Removed (Orig (I)) then
            Levels (I) := (if I > F then Levels (I - 1) else Para);
         end if;
      end loop;
   end Resolve_In;

   --  Resolve_In with its storage on the heap, released as it leaves.
   procedure Resolve_Paragraph
     (Orig      : Class_Array;
      Has_Codes : Boolean;
      Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with Pre => Orig'First > 0 and then Orig'Last < Positive'Last
               and then Levels'First = Orig'First and then Levels'Last = Orig'Last
               and then (if Has_Codes then
                           Codes'First = Orig'First and then Codes'Last = Orig'Last);

   procedure Resolve_Paragraph
     (Orig      : Class_Array;
      Has_Codes : Boolean;
      Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with SPARK_Mode => Off
   is
      subtype As_Orig is Work.Natural_Arrays.Holder (Orig'First, Orig'Last);
      subtype As_Long is Work.Natural_Arrays.Holder (1, Orig'Length);
      T : Class_Arrays.Holder (Orig'First, Orig'Last);
      Match, Pos_In_K, Run_Of, Emb : As_Orig;
      Stack, K, Run_Start, Run_End, Seq_Of, Seq_Len, Seq_Off, Chars : As_Long;
   begin
      Resolve_In
        (Orig, Has_Codes, Codes, Direction, Levels, Para, T.Data.all,
         Match.Data.all, Pos_In_K.Data.all, Run_Of.Data.all, Emb.Data.all,
         Stack.Data.all, K.Data.all, Run_Start.Data.all, Run_End.Data.all,
         Seq_Of.Data.all, Seq_Len.Data.all, Seq_Off.Data.all, Chars.Data.all);
   end Resolve_Paragraph;

   --  P1: each paragraph, ended by B or the text's end, on its own.
   procedure Resolve_Text
     (Orig      : Class_Array;
      Has_Codes : Boolean;
      Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with Pre => Levels'First = Orig'First and then Levels'Last = Orig'Last
               and then Orig'Last < Positive'Last
               and then (if Has_Codes then
                           Codes'First = Orig'First and then Codes'Last = Orig'Last)
   is
      First : Integer := Orig'First;
      P     : Level;
   begin
      Levels := [others => 0];
      Para := (if Direction = Given_RTL then 1 else 0);
      while First <= Orig'Last loop
         pragma Loop_Invariant (First >= Orig'First);
         pragma Loop_Variant (Increases => First);
         declare
            Last : Natural := First;
         begin
            while Last < Orig'Last and then Orig (Last) /= B loop
               pragma Loop_Invariant (Last >= First);
               pragma Loop_Variant (Increases => Last);
               Last := Last + 1;
            end loop;
            Resolve_Paragraph
              (Orig (First .. Last), Has_Codes,
               (if Has_Codes then Codes (First .. Last) else Codes),
               Direction, Levels (First .. Last), P);
            if First = Orig'First then
               Para := P;
            end if;
            First := Last + 1;
         end;
      end loop;
   end Resolve_Text;

   --  Resolve, Classes its working storage, as long as Codes.
   procedure Resolve_Codes
     (Codes     : Code_Array;
      Classes   : in out Class_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with Pre => Levels'First = Codes'First and then Levels'Last = Codes'Last
               and then Classes'First = Codes'First and then Classes'Last = Codes'Last
               and then Codes'Last < Positive'Last
   is
   begin
      for I in Codes'Range loop
         Classes (I) := Class_Of (Codes (I));
      end loop;
      Resolve_Text (Classes, True, Codes, Direction, Levels, Para);
   end Resolve_Codes;

   procedure Resolve
     (Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   with SPARK_Mode => Off
   is
      Classes : Class_Arrays.Holder (Codes'First, Codes'Last);
   begin
      Resolve_Codes (Codes, Classes.Data.all, Direction, Levels, Para);
   end Resolve;

   procedure Resolve_Classes
     (Classes   : Class_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   is
      No_Codes : constant Code_Array (1 .. 0) := [];
   begin
      Resolve_Text (Classes, False, No_Codes, Direction, Levels, Para);
   end Resolve_Classes;

   procedure Reset_Whitespace
     (Classes : Class_Array;
      Para    : Level;
      Levels  : in out Level_Array)
   is
      Trailing : Boolean := True;
   begin
      for I in reverse Classes'Range loop
         if Classes (I) in S | B then
            Levels (I) := Para;
            Trailing := True;
         elsif Classes (I) in WS | LRI | RLI | FSI | PDI or else Is_Removed (Classes (I)) then
            if Trailing then
               Levels (I) := Para;
            end if;
         else
            Trailing := False;
         end if;
      end loop;
   end Reset_Whitespace;

   procedure Visual_Order
     (Levels : Level_Array;
      Order  : out Index_Array)
   is
      Highest   : Level := 0;
      Least_Odd : Level := Level'Last;
   begin
      for I in Order'Range loop
         Order (I) := I;
         Highest := Level'Max (Highest, Levels (I));
         if Levels (I) mod 2 = 1 then
            Least_Odd := Level'Min (Least_Odd, Levels (I));
         end if;
         pragma Loop_Invariant
           (for all X in Order'First .. I =>
              Order (X)'Initialized and then Order (X) in Levels'Range);
      end loop;
      --  Without an odd level every run is turned around an even number
      --  of times: the order stays.
      if Least_Odd = Level'Last then
         return;
      end if;
      for Lv in reverse Least_Odd .. Highest loop
         pragma Loop_Invariant
           (Order'Initialized
            and then (for all X in Order'Range => Order (X) in Levels'Range));
         declare
            I : Natural := Order'First;
         begin
            while I <= Order'Last loop
               pragma Loop_Invariant
                 (I >= Order'First and then Order'Initialized
                  and then (for all X in Order'Range => Order (X) in Levels'Range));
               pragma Loop_Variant (Increases => I);
               if Levels (Order (I)) >= Lv then
                  declare
                     J : Natural := I;
                  begin
                     while J < Order'Last and then Levels (Order (J + 1)) >= Lv loop
                        pragma Loop_Invariant (J >= I);
                        pragma Loop_Variant (Increases => J);
                        J := J + 1;
                     end loop;
                     declare
                        A : Natural := I;
                        Z : Natural := J;
                     begin
                        while A < Z loop
                           pragma Loop_Invariant
                             (A >= I and then Z <= J and then Order'Initialized
                              and then (for all X in Order'Range => Order (X) in Levels'Range));
                           pragma Loop_Variant (Decreases => Z - A);
                           declare
                              Swap : constant Positive := Order (A);
                           begin
                              Order (A) := Order (Z);
                              Order (Z) := Swap;
                           end;
                           A := A + 1;
                           Z := Z - 1;
                        end loop;
                     end;
                     I := J + 1;
                  end;
               else
                  I := I + 1;
               end if;
            end loop;
         end;
      end loop;
   end Visual_Order;

end Adi.Bidi.Algorithm;
