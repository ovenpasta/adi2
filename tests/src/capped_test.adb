--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Vectors;
with Test_Support; use Test_Support;
with Adi.Capped;

procedure Capped_Test is

   package Int_Vectors is new Ada.Containers.Vectors (Positive, Integer);

   Limit : constant := 3;

   package Ints is new Adi.Capped.Vectors (Int_Vectors, Limit);
   package No_Ints is new Adi.Capped.Vectors (Int_Vectors, 0);
   package Text is new Adi.Capped.Strings (5);
   package No_Text is new Adi.Capped.Strings (0);
   package All_Ints is new Adi.Capped.Vectors (Int_Vectors, Natural'Last);
   package All_Text is new Adi.Capped.Strings (Natural'Last);

   function Of_Length (N : Natural) return Int_Vectors.Vector is
      V : Int_Vectors.Vector;
   begin
      for I in 1 .. N loop
         V.Append (100 + I);
      end loop;
      return V;
   end Of_Length;

   function Sum (V : Int_Vectors.Vector) return Integer is
      Total : Integer := 0;
   begin
      for X of V loop
         Total := Total + X;
      end loop;
      return Total;
   end Sum;

   procedure Test_Vector is
      V : Ints.Capped_Vector;
   begin
      Section ("vector");
      Assert (V.Length = 0 and then V.Last_Index = 0, "starts empty");
      Assert (not V.Full and then V.Has_Room (Limit) and then not V.Has_Room (Limit + 1),
              "empty: room for Limit, not one more");
      Assert (V.Append (Int_Vectors.Empty_Vector), "an empty batch fits");
      Assert (V.Append (1) and then V.Append (2), "appends within Limit");
      Assert (V (1) = 1 and then V (2) = 2 and then V.Element (2) = 2, "indexed as appended");
      Assert (V.Append (3), "the append reaching Limit");
      Assert (V.Full and then V.Length = Limit and then not V.Has_Room,
              "full at Limit");
      Assert (V.Has_Room (0) and then V.Append (Int_Vectors.Empty_Vector),
              "full: an empty batch still fits");
      Assert (not V.Append (4), "one past Limit is refused");
      Assert (V.Length = Limit and then V.Last_Index = Limit and then V (Limit) = 3,
              "a refused append leaves it as it was");
      Assert (Sum (V.Contents) = 6, "Contents reads the elements");

      V.Clear;
      Assert (V.Length = 0 and then V.Last_Index = 0 and then not V.Full, "Clear empties it");
      Assert (V.Append (7) and then V (1) = 7, "and it takes elements again");
   end Test_Vector;

   procedure Test_Vector_Batch is
      V : Ints.Capped_Vector;
   begin
      Section ("vector batch");
      Assert (not V.Append (Of_Length (Limit + 1)), "a batch past Limit is refused");
      Assert (V.Length = 0, "none of it appended");
      Assert (V.Append (1), "one in");
      Assert (not V.Append (Of_Length (Limit)), "a batch straddling Limit is refused");
      Assert (V.Length = 1 and then V (1) = 1, "whole, none of it appended");
      Assert (V.Append (Of_Length (Limit - 1)), "a batch reaching Limit fits");
      Assert (V.Full and then V (2) = 101 and then V (Limit) = 100 + Limit - 1,
              "appended in order");
   end Test_Vector_Batch;

   procedure Test_Vector_Zero is
      V : No_Ints.Capped_Vector;
   begin
      Section ("vector, limit 0");
      Assert (V.Full and then not V.Has_Room, "full from the start");
      Assert (not V.Append (1), "refuses an element");
      Assert (not V.Append (Of_Length (1)), "refuses a batch");
      Assert (V.Append (Int_Vectors.Empty_Vector), "takes an empty batch");
      Assert (V.Length = 0, "holds nothing");
   end Test_Vector_Zero;

   procedure Test_String is
      S : Text.Capped_String;
   begin
      Section ("string");
      Assert (S.Length = 0 and then S.To_String = "" and then not S.Full, "starts empty");
      Assert (S.Append (""), "an empty append fits");
      Assert (S.Append ("abc"), "appends within Limit");
      Assert (not S.Append ("def"), "an append straddling Limit is refused");
      Assert (S.To_String = "abc", "whole: none of it appended");
      Assert (S.Has_Room (2) and then not S.Has_Room (3), "room for what is left");
      Assert (S.Append ('d') and then S.Append ("e"), "appends reaching Limit");
      Assert (S.Full and then S.Length = 5 and then S.To_String = "abcde", "full at Limit");
      Assert (not S.Append ('f') and then not S.Append ("f"), "one past Limit is refused");
      Assert (S.Append (""), "full: an empty append still fits");
      Assert (S.To_String = "abcde", "a refused append leaves it as it was");

      S.Clear;
      Assert (S.Length = 0 and then S.To_String = "", "Clear empties it");
      Assert (S.Append ("vwxyz") and then S.Full, "and it fills again");
      Assert (not S.Append ("too long"), "a single append past Limit is refused");
   end Test_String;

   procedure Test_String_Zero is
      S : No_Text.Capped_String;
   begin
      Section ("string, limit 0");
      Assert (S.Full and then not S.Has_Room, "full from the start");
      Assert (not S.Append ('a') and then not S.Append ("a"), "refuses a character");
      Assert (S.Append (""), "takes an empty append");
      Assert (S.To_String = "", "holds nothing");
   end Test_String_Zero;

   procedure Test_No_Limit is
      V : All_Ints.Capped_Vector;
      S : All_Text.Capped_String;
   begin
      Section ("limit Natural'Last");
      Assert (V.Has_Room (Natural'Last) and then not V.Full, "an empty vector has room for all");
      Assert (V.Append (1) and then not V.Has_Room (Natural'Last)
              and then V.Has_Room (Natural'Last - 1),
              "after one append, room for one fewer");
      Assert (V.Append (Of_Length (3)) and then V.Length = 4 and then V (4) = 103,
              "a batch is appended");
      Assert (S.Has_Room (Natural'Last) and then not S.Full, "an empty string has room for all");
      Assert (S.Append ('a') and then not S.Has_Room (Natural'Last)
              and then S.Has_Room (Natural'Last - 1),
              "after one append, room for one fewer");
      Assert (S.Append ("bcd") and then S.To_String = "abcd", "and takes more");
   end Test_No_Limit;

begin
   Start_Suite ("Capped Test");

   Test_Vector;
   Test_Vector_Batch;
   Test_Vector_Zero;
   Test_String;
   Test_String_Zero;
   Test_No_Limit;

   Finish;
end Capped_Test;
