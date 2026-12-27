--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Unchecked_Deallocation;
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Adi.Image_Decoder;
with Adi.Log;
with Adi.SDL;         use Adi.SDL;
with Adi.SDL.Surface; use Adi.SDL.Surface;

package body Adi.Animated_Image is
   procedure Free_Animated is new Ada.Unchecked_Deallocation
     (Object => Animated_Image'Class,
      Name   => Animated_Image_Access);


   function Advance_By
     (Anim : in out Animated_Image;
      DT   : Duration) return Boolean;

   --  The animation of Frames, whose surfaces it takes or destroys.
   function Build
     (Frames : in out Adi.Image_Decoder.Frame_Vectors.Vector;
      Label  : String) return Animation_Handle
   is
      Result : Animated_Image_Access := null;

      --  Nulls as it destroys, so a later failure cannot do it twice.
      procedure Discard_Frames is
      begin
         for F of Frames loop
            if F.Surface /= null then
               SDL_DestroySurface (F.Surface);
               F.Surface := null;
            end if;
         end loop;
      end Discard_Frames;

      --  Whatever frames were built go with the record, textures and all.
      procedure Reclaim (A : in out Animated_Image_Access) is
      begin
         if A /= null then
            Destroy (A.all);
            Free_Animated (A);
         end if;
      end Reclaim;
   begin
      if Frames.Is_Empty then
         Adi.Log.Error ("Failed to load animated image: " & Label);
         return Null_Animation_Handle;
      end if;

      Result := new Animated_Image;
      Result.Width := Pixel_Type (Frames.First_Element.Surface.w);
      Result.Height := Pixel_Type (Frames.First_Element.Surface.h);

      for F of Frames loop
         declare
            Img : Image_Owner;
         begin
            --  The surface is the vector's, and then the image's, until
            --  the record's frames take the image.
            Img := Create_From_Surface
              (F.Surface, Group => Result.Group'Unchecked_Access);
            if Adi.Image.Is_Owned (Img) then
               F.Surface := null;
               Result.Frames.Append
                 (Frame_Info'(Image    => Img,
                              Delay_MS => (if F.Delay_Ms <= 10 then 100 else F.Delay_Ms)));
               Adi.Image.Release (Img);
            end if;
         exception
            when others =>
               if Adi.Image.Is_Owned (Img) then
                  F.Surface := null;
                  Adi.Image.Release (Img);
               end if;
               raise;
         end;
      end loop;

      Discard_Frames;

      if Result.Frames.Is_Empty then
         Adi.Log.Error
           ("Failed to create any animation frame surfaces: " & Label);
         Reclaim (Result);
         return Null_Animation_Handle;
      end if;

      Result.Current_Frame := 1;
      Result.Elapsed_MS := 0.0;
      Result.Playing := True;
      Result.Looping := True;
      return (Id => Animation_Stores.Register (Result));

   exception
      when others =>
         Reclaim (Result);
         Discard_Frames;
         raise;
   end Build;

   function Load_From_File (Path : String) return Animation_Handle is
      Frames : Adi.Image_Decoder.Frame_Vectors.Vector :=
        Adi.Image_Decoder.Decode_Frames_File (Path);
   begin
      return Build (Frames, Path);
   end Load_From_File;

   function Load_From_Memory
     (Data   : System.Address;
      Length : System.Storage_Elements.Storage_Count)
      return Animation_Handle
   is
      Frames : Adi.Image_Decoder.Frame_Vectors.Vector :=
        Adi.Image_Decoder.Decode_Frames (Data, Length);
   begin
      return Build (Frames, "(memory)");
   end Load_From_Memory;

   function Advance
     (Anim : in out Animated_Image; DT : Duration) return Boolean is
   begin
      --  Stepping by hand moves the timeline without the sampled clock
      --  knowing, so the next sample must anchor rather than charge for
      --  the step just given and the time since.
      Adi.Playback_Clock.Reanchor (Anim.Clock);
      return Advance_By (Anim, DT);
   end Advance;

   function Advance_At
     (Anim   : in out Animated_Image;
      Sample : Adi.Clock.Time) return Boolean
   is
      Tick : Adi.Playback_Clock.Sample_Result;
   begin
      Tick := Adi.Playback_Clock.Sample (Anim.Clock, Sample);

      case Tick.Kind is
         when Adi.Playback_Clock.Ignored =>
            return False;

         when Adi.Playback_Clock.Anchored =>
            --  Nothing to charge, and a frame is already showing: the
            --  first is selected at load rather than on first advance.
            return False;

         when Adi.Playback_Clock.Elapsed =>
            --  Sampled before this, so a pause is consumed as it passes
            --  rather than delivered in one leap on resume.
            if not Anim.Playing then
               return False;
            end if;
            return Advance_By (Anim, Tick.Span);
      end case;
   end Advance_At;

   function Is_Valid (Anim : Animated_Image) return Boolean is
   begin
      return not Anim.Frames.Is_Empty;
   end Is_Valid;

   procedure Get_Size
     (Anim   : Animated_Image;
      Width  : out Pixel_Type;
      Height : out Pixel_Type)
   is
   begin
      Width := Anim.Width;
      Height := Anim.Height;
   end Get_Size;

   function Get_Frame_Count (Anim : Animated_Image) return Natural is
   begin
      return Natural (Anim.Frames.Length);
   end Get_Frame_Count;

   function Get_Current_Frame_Index (Anim : Animated_Image) return Natural is
   begin
      if Anim.Frames.Is_Empty then
         return 0;
      end if;

      return Anim.Current_Frame;
   end Get_Current_Frame_Index;

   function Get_Current_Image (Anim : Animated_Image) return Image_Handle is
   begin
      if Anim.Frames.Is_Empty then
         return Null_Image_Handle;
      end if;

      if Anim.Current_Frame = 0
        or else Anim.Current_Frame > Natural (Anim.Frames.Length)
      then
         return Null_Image_Handle;
      end if;

      return Adi.Image.To_Handle
        (Anim.Frames.Element (Positive (Anim.Current_Frame)).Image);
   end Get_Current_Image;

   procedure Start (Anim : in out Animated_Image) is
   begin
      --  Resuming re-anchors, so the pause is not charged as elapsed.
      Adi.Playback_Clock.Reanchor (Anim.Clock);
      if not Anim.Frames.Is_Empty then
         Anim.Playing := True;
      end if;
   end Start;

   procedure Stop (Anim : in out Animated_Image) is
   begin
      Anim.Playing := False;
   end Stop;

   function Is_Playing (Anim : Animated_Image) return Boolean is
   begin
      return Anim.Playing and then not Anim.Frames.Is_Empty;
   end Is_Playing;

   procedure Set_Looping (Anim : in out Animated_Image; Value : Boolean := True) is
   begin
      Anim.Looping := Value;
   end Set_Looping;

   function Is_Looping (Anim : Animated_Image) return Boolean is
   begin
      return Anim.Looping;
   end Is_Looping;

   procedure Reset (Anim : in out Animated_Image) is
   begin
      Adi.Playback_Clock.Reanchor (Anim.Clock);
      if Anim.Frames.Is_Empty then
         Anim.Current_Frame := 0;
      else
         Anim.Current_Frame := 1;
      end if;
      Anim.Elapsed_MS := 0.0;
   end Reset;

   --  The stepping itself. Both ways in share it; what differs is what
   --  they do to the sampled anchor.
   function Advance_By
     (Anim : in out Animated_Image;
      DT   : Duration) return Boolean
   is
      Changed : Boolean := False;
      Last    : constant Natural := Natural (Anim.Frames.Length);
      Frame_Delay : Natural;
   begin
      if Last = 0 or else not Anim.Playing then
         return False;
      end if;

      if Anim.Current_Frame = 0 or else Anim.Current_Frame > Last then
         Anim.Current_Frame := 1;
         Anim.Elapsed_MS := 0.0;
      end if;

      Anim.Elapsed_MS := Anim.Elapsed_MS + Float (DT) * 1_000.0;

      --  A step large enough to overflow leaves the playhead with no
      --  position on any timeline, and one that goes backwards past the
      --  start has none either.  Both restart the cycle.
      if not Anim.Elapsed_MS'Valid or else Anim.Elapsed_MS < 0.0 then
         Anim.Elapsed_MS := 0.0;
      end if;

      --  Whole cycles are dropped by division rather than walked frame
      --  by frame: the walk takes as many iterations as there are frames
      --  in the step, and past 2**24 frame delays it stops moving a
      --  Float at all.  Dropping them lands on the frame the walk would
      --  have reached, so the report of a new frame is kept.
      if Anim.Looping then
         declare
            Cycle : Float := 0.0;
         begin
            for I in 1 .. Last loop
               Cycle := Cycle + Float (Anim.Frames.Element (I).Delay_MS);
            end loop;

            if Cycle > 0.0 and then Anim.Elapsed_MS >= Cycle then
               Anim.Elapsed_MS :=
                 Anim.Elapsed_MS
                   - Cycle * Float'Floor (Anim.Elapsed_MS / Cycle);

               --  Rounding in that division can land just outside the
               --  window it is meant to produce.
               if Anim.Elapsed_MS not in 0.0 .. Cycle then
                  Anim.Elapsed_MS := 0.0;
               end if;
               Changed := True;
            end if;
         end;
      end if;

      loop
         Frame_Delay :=
           Anim.Frames.Element (Positive (Anim.Current_Frame)).Delay_MS;
         exit when Anim.Elapsed_MS < Float (Frame_Delay);

         Anim.Elapsed_MS := Anim.Elapsed_MS - Float (Frame_Delay);

         if Anim.Current_Frame = Last then
            if Anim.Looping then
               Anim.Current_Frame := 1;
               Changed := True;
            else
               Anim.Playing := False;
               Anim.Elapsed_MS := 0.0;
               exit;
            end if;
         else
            Anim.Current_Frame := Anim.Current_Frame + 1;
            Changed := True;
         end if;
      end loop;

      return Changed;
   end Advance_By;

   procedure Destroy (Anim : in out Animated_Image) is
   begin
      --  Before the frames, and explicitly: the textures made from them
      --  live in renderers, and releasing the group is what takes them
      --  out of each one. Finalisation would do it eventually, but only
      --  after these images were already gone.
      Adi.Texture_Cache.Release (Anim.Group);

      if not Anim.Frames.Is_Empty then
         --  Released one by one, before the vector is emptied: when a
         --  vector finalises the elements it drops is unspecified, and
         --  these have to go with the group they were made for.
         for F of Anim.Frames loop
            Adi.Image.Release (F.Image);
         end loop;
         Anim.Frames.Clear;
      end if;

      Anim.Width := 0.0;
      Anim.Height := 0.0;
      Anim.Current_Frame := 0;
      Anim.Elapsed_MS := 0.0;
      Anim.Playing := False;
   end Destroy;

   ---------------------------------------------------------------------------
   --  Handles
   ---------------------------------------------------------------------------

   --  Null for a stale handle: the animation it named has been
   --  destroyed, and the operation has nothing to do.
   function Resolve (H : Animation_Handle) return Animated_Image_Access
   is (Animation_Stores.Get (H.Id));

   function Is_Valid (H : Animation_Handle) return Boolean is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return A /= null and then Is_Valid (A.all);
   end Is_Valid;

   procedure Get_Size
     (H      : Animation_Handle;
      Width  : out Pixel_Type;
      Height : out Pixel_Type)
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A = null then
         Width := 0.0;
         Height := 0.0;
         return;
      end if;
      Get_Size (A.all, Width, Height);
   end Get_Size;

   function Get_Frame_Count (H : Animation_Handle) return Natural is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return (if A = null then 0 else Get_Frame_Count (A.all));
   end Get_Frame_Count;

   function Get_Current_Frame_Index
     (H : Animation_Handle) return Natural
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return (if A = null then 0 else Get_Current_Frame_Index (A.all));
   end Get_Current_Frame_Index;

   function Get_Current_Image
     (H : Animation_Handle) return Image_Handle
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return (if A = null then Null_Image_Handle
              else Get_Current_Image (A.all));
   end Get_Current_Image;

   procedure Start (H : Animation_Handle) is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A /= null then
         Start (A.all);
      end if;
   end Start;

   procedure Stop (H : Animation_Handle) is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A /= null then
         Stop (A.all);
      end if;
   end Stop;

   function Is_Playing (H : Animation_Handle) return Boolean is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return A /= null and then Is_Playing (A.all);
   end Is_Playing;

   procedure Set_Looping
     (H : Animation_Handle; Value : Boolean := True)
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A /= null then
         Set_Looping (A.all, Value);
      end if;
   end Set_Looping;

   function Is_Looping (H : Animation_Handle) return Boolean is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return A /= null and then Is_Looping (A.all);
   end Is_Looping;

   procedure Reset (H : Animation_Handle) is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A /= null then
         Reset (A.all);
      end if;
   end Reset;

   function Advance
     (H : Animation_Handle; DT : Duration) return Boolean
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return A /= null and then Advance (A.all, DT);
   end Advance;

   function Advance_At
     (H      : Animation_Handle;
      Sample : Adi.Clock.Time) return Boolean
   is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      return A /= null and then Advance_At (A.all, Sample);
   end Advance_At;

   procedure Destroy (H : in out Animation_Handle) is
      A : constant Animated_Image_Access := Resolve (H);
   begin
      if A /= null then
         Destroy (A.all);
         Animation_Stores.Request_Destroy (H.Id);
      end if;
      H := Null_Animation_Handle;
   end Destroy;

end Adi.Animated_Image;
