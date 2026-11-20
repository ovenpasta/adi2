--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

package body Adi.Bidi.Algorithm is

   type Natural_Array is array (Positive range <>) of Natural;
   package Natural_Arrays is new Adi.Heap_Arrays (Natural, Natural_Array, 0);

   function Class_Of (Code : Code_Point) return Bidi_Class is
      Lo : Natural := Ranges'First;
      Hi : Natural := Ranges'Last;
   begin
      while Lo <= Hi loop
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
   function Bracket_Of (Code : Code_Point) return Natural is
      Lo : Natural := Brackets'First;
      Hi : Natural := Brackets'Last;
   begin
      while Lo <= Hi loop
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
   function Next_Odd (Lv : Natural) return Natural is
     (if Lv mod 2 = 1 then Lv + 2 else Lv + 1);
   function Next_Even (Lv : Natural) return Natural is
     (if Lv mod 2 = 0 then Lv + 2 else Lv + 1);

   --  One paragraph, B at most as its last character. Has_Codes: Codes
   --  holds its code points, indexed as Orig, for bracket pairs.
   procedure Resolve_Paragraph
     (Orig      : Class_Array;
      Has_Codes : Boolean;
      Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   is
      F    : constant Positive := Orig'First;
      Last : constant Natural := Orig'Last;
      N    : constant Natural := Orig'Length;

      T_H       : Class_Arrays.Holder (F, Last);
      T         : Class_Array renames T_H.Data.all;
      --  An isolate initiator's matching PDI and a PDI's initiator.
      Match_H   : Natural_Arrays.Holder (F, Last);
      Match     : Natural_Array renames Match_H.Data.all;
      --  The characters X9 keeps, in order; each kept one's place among
      --  them and its level run.
      K_H       : Natural_Arrays.Holder (1, N);
      K         : Natural_Array renames K_H.Data.all;
      K_Len     : Natural := 0;
      Pos_H     : Natural_Arrays.Holder (F, Last);
      Pos_In_K  : Natural_Array renames Pos_H.Data.all;
      Run_Of_H  : Natural_Arrays.Holder (F, Last);
      Run_Of    : Natural_Array renames Run_Of_H.Data.all;

      --  P2, P3 over From .. To: 1 when its first strong character is R
      --  or AL, 0 when L, Default with none. Isolates are passed over:
      --  each is visited from its own initiator only, so every FSI of
      --  the paragraph scanning its own content costs the paragraph's
      --  length in all.
      function First_Strong_Level (From, To : Integer; Default : Level) return Level is
         I : Integer := From;
      begin
         while I <= To loop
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

   begin
      Levels := [others => 0];
      Para := 0;
      if N = 0 then
         return;
      end if;
      for I in Orig'Range loop
         T (I) := Orig (I);
      end loop;

      --  BD9: matching PDIs.
      declare
         Stack_H : Natural_Arrays.Holder (1, N);
         Stack   : Natural_Array renames Stack_H.Data.all;
         Top     : Natural := 0;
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
         end loop;
      end;

      Para :=
        (case Direction is
            when Given_LTR => 0,
            when Given_RTL => 1,
            when Auto      => First_Strong_Level (F, Last, 0));

      --  X1 to X8.
      declare
         type Override_Status is (Neutral, Override_L, Override_R);
         type Status_Entry is record
            Lv       : Level := 0;
            Override : Override_Status := Neutral;
            Isolate  : Boolean := False;
         end record;
         Stack : array (1 .. Max_Depth + 2) of Status_Entry;
         Depth : Positive := 1;
         Overflow_Isolates   : Natural := 0;
         Overflow_Embeddings : Natural := 0;
         Valid_Isolates      : Natural := 0;

         procedure Push (Lv : Natural; Override : Override_Status; Isolate : Boolean) is
         begin
            Depth := Depth + 1;
            Stack (Depth) := (Lv, Override, Isolate);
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
                                  (I + 1, (if Match (I) /= 0 then Match (I) - 1 else Last), 0) = 1);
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
      end;

      --  X9: the characters kept.
      for I in Orig'Range loop
         if not Is_Removed (Orig (I)) then
            K_Len := K_Len + 1;
            K (K_Len) := I;
            Pos_In_K (I) := K_Len;
         end if;
      end loop;

      if K_Len > 0 then
         --  X10: level runs, then isolating run sequences (BD13).
         declare
            Run_Start_H : Natural_Arrays.Holder (1, K_Len);
            Run_Start   : Natural_Array renames Run_Start_H.Data.all;
            Run_End_H   : Natural_Arrays.Holder (1, K_Len);
            Run_End     : Natural_Array renames Run_End_H.Data.all;
            Runs        : Natural := 0;
            Seq_Of_H    : Natural_Arrays.Holder (1, K_Len);
            Seq_Of      : Natural_Array renames Seq_Of_H.Data.all;
            Seqs        : Natural := 0;
            Seq_Len_H   : Natural_Arrays.Holder (1, K_Len);
            Seq_Len     : Natural_Array renames Seq_Len_H.Data.all;
            Seq_Off_H   : Natural_Arrays.Holder (1, K_Len);
            Seq_Off     : Natural_Array renames Seq_Off_H.Data.all;
            Chars_H     : Natural_Arrays.Holder (1, K_Len);
            Chars       : Natural_Array renames Chars_H.Data.all;
            --  Bracket pairs of one sequence, in the order of their
            --  opening brackets; shared by the sequences.
            Open_H      : Natural_Arrays.Holder (1, K_Len / 2 + 1);
            Pair_Open   : Natural_Array renames Open_H.Data.all;
            Close_H     : Natural_Arrays.Holder (1, K_Len / 2 + 1);
            Pair_Close  : Natural_Array renames Close_H.Data.all;
            --  The explicit levels, which sos and eos read while the
            --  implicit ones are written over Levels.
            Emb_H       : Natural_Arrays.Holder (F, Last);
            Emb         : Natural_Array renames Emb_H.Data.all;
         begin
            for J in 1 .. K_Len loop
               Emb (K (J)) := Levels (K (J));
            end loop;
            for J in 1 .. K_Len loop
               if J = 1 or else Emb (K (J)) /= Emb (K (J - 1)) then
                  Runs := Runs + 1;
                  Run_Start (Runs) := J;
               end if;
               Run_End (Runs) := J;
               Run_Of (K (J)) := Runs;
            end loop;

            for R_Index in 1 .. Runs loop
               declare
                  First_C : constant Positive := K (Run_Start (R_Index));
                  Opener  : constant Natural :=
                    (if Orig (First_C) = PDI then Match (First_C) else 0);
               begin
                  if Opener /= 0
                    and then Pos_In_K (Opener) = Run_End (Run_Of (Opener))
                  then
                     Seq_Of (R_Index) := Seq_Of (Run_Of (Opener));
                  else
                     Seqs := Seqs + 1;
                     Seq_Of (R_Index) := Seqs;
                  end if;
                  Seq_Len (Seq_Of (R_Index)) :=
                    Seq_Len (Seq_Of (R_Index)) + Run_End (R_Index) - Run_Start (R_Index) + 1;
               end;
            end loop;

            declare
               Fill_H : Natural_Arrays.Holder (1, Seqs);
               Fill   : Natural_Array renames Fill_H.Data.all;
               Next   : Natural := 0;
            begin
               for S_Index in 1 .. Seqs loop
                  Seq_Off (S_Index) := Next;
                  Fill (S_Index) := Next;
                  Next := Next + Seq_Len (S_Index);
               end loop;
               for R_Index in 1 .. Runs loop
                  for J in Run_Start (R_Index) .. Run_End (R_Index) loop
                     Fill (Seq_Of (R_Index)) := Fill (Seq_Of (R_Index)) + 1;
                     Chars (Fill (Seq_Of (R_Index))) := K (J);
                  end loop;
               end loop;
            end;

            for S_Index in 1 .. Seqs loop
               declare
                  S     : Natural_Array renames
                    Chars (Seq_Off (S_Index) + 1 .. Seq_Off (S_Index) + Seq_Len (S_Index));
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
                        if T (S (I)) = ET then
                           declare
                              J : Natural := I;
                           begin
                              while J < M and then T (S (J + 1)) = ET loop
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

                  --  N0: bracket pairs (BD16), then each resolved in the
                  --  order of its opening bracket.
                  if Has_Codes then
                     declare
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

                           procedure Set_Pair (Pos : Positive; Dir : Bidi_Class) is
                              J : Natural := Pos + 1;
                           begin
                              T (S (Pos)) := Dir;
                              while J <= M and then Orig (S (J)) = NSM loop
                                 T (S (J)) := Dir;
                                 J := J + 1;
                              end loop;
                           end Set_Pair;
                        begin
                           for P in 1 .. Pairs loop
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
                     end;
                  end if;

                  --  N1, N2.
                  declare
                     I : Natural := SF;
                  begin
                     while I <= M loop
                        if Is_NI (T (S (I))) then
                           declare
                              J      : Natural := I;
                              Before : Bidi_Class;
                              After  : Bidi_Class;
                           begin
                              while J < M and then Is_NI (T (S (J + 1))) loop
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
                  end;

                  --  I1, I2.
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
               end;
            end loop;
         end;
      end if;

      --  What X9 removed takes the level before it.
      for I in Orig'Range loop
         if Is_Removed (Orig (I)) then
            Levels (I) := (if I > F then Levels (I - 1) else Para);
         end if;
      end loop;
   end Resolve_Paragraph;

   --  P1: each paragraph, ended by B or the text's end, on its own.
   procedure Resolve_Text
     (Orig      : Class_Array;
      Has_Codes : Boolean;
      Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   is
      First : Positive := Orig'First;
      P     : Level;
   begin
      Para := (if Direction = Given_RTL then 1 else 0);
      while First <= Orig'Last loop
         declare
            Last : Natural := First;
         begin
            while Last < Orig'Last and then Orig (Last) /= B loop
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

   procedure Resolve
     (Codes     : Code_Array;
      Direction : Paragraph_Direction;
      Levels    : out Level_Array;
      Para      : out Level)
   is
      Classes_H : Class_Arrays.Holder (Codes'First, Codes'Last);
      Classes   : Class_Array renames Classes_H.Data.all;
   begin
      for I in Codes'Range loop
         Classes (I) := Class_Of (Codes (I));
      end loop;
      Resolve_Text (Classes, True, Codes, Direction, Levels, Para);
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
      for I in Levels'Range loop
         Order (I) := I;
         Highest := Level'Max (Highest, Levels (I));
         if Levels (I) mod 2 = 1 then
            Least_Odd := Level'Min (Least_Odd, Levels (I));
         end if;
      end loop;
      --  Without an odd level every run is turned around an even number
      --  of times: the order stays.
      if Least_Odd = Level'Last then
         return;
      end if;
      for Lv in reverse Least_Odd .. Highest loop
         declare
            I : Natural := Order'First;
         begin
            while I <= Order'Last loop
               if Levels (Order (I)) >= Lv then
                  declare
                     J : Natural := I;
                  begin
                     while J < Order'Last and then Levels (Order (J + 1)) >= Lv loop
                        J := J + 1;
                     end loop;
                     declare
                        A : Natural := I;
                        Z : Natural := J;
                     begin
                        while A < Z loop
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
