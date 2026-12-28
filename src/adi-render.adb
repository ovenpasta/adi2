--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Hashed_Sets;
with Ada.Containers.Vectors;
with Ada.Unchecked_Deallocation;
with Interfaces.C.Strings;
with System.Storage_Elements;
with Adi.C_Text;
with Adi.Render_Device.SDL;
with Adi.SDL.Render; use Adi.SDL.Render;
with Adi.SDL.TTF; use Adi.SDL.TTF;
with Adi.SDL.TTF.TextEngine; use Adi.SDL.TTF.TextEngine;

package body Adi.Render is

   use type System.Storage_Elements.Integer_Address;

   function Hash (T : TTF_Text_Access) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod
        (System.Storage_Elements.To_Integer (T.all'Address) / 16));

   package Text_Sets is new Ada.Containers.Hashed_Sets
     (Element_Type        => TTF_Text_Access,
      Hash                => Hash,
      Equivalent_Elements => "=");

   type Render_Data is limited record
      Renderer    : SDL_Renderer_Ptr;
      Device      : aliased Adi.Render_Device.SDL.Renderer_Device;
      Text_Engine : TTF_TextEngine_Access := null;
      Textures    : Adi.Texture_Cache.Cache;
      Serial      : Context_Serial := 0;
      Recovery    : Natural := 0;
      --  The text objects made with Text_Engine and not yet released.
      Texts       : Text_Sets.Set;
   end record;

   procedure Free is new Ada.Unchecked_Deallocation
     (Render_Data, Render_Data_Access);

   package Data_Vectors is new Ada.Containers.Vectors
     (Positive, Render_Data_Access);

   --  The contexts not yet destroyed, which a Cached_Text finds its
   --  owner among by serial.
   Live        : Data_Vectors.Vector;
   Last_Serial : Context_Serial := 0;
   Recovered   : Natural := 0;

   function Find_Live (Serial : Context_Serial) return Render_Data_Access is
   begin
      if Serial /= 0 then
         for D of Live loop
            if D.Serial = Serial then
               return D;
            end if;
         end loop;
      end if;
      return null;
   end Find_Live;

   ------------
   -- Create --
   ------------

   procedure Create
     (Ctx      : in out Render_Context;
      Renderer : SDL_Renderer_Ptr;
      Recovery : Boolean := False)
   is
   begin
      Ctx.Data := new Render_Data'
        (Renderer => Renderer,
         Device   => Adi.Render_Device.SDL.Create (Renderer),
         others   => <>);
      if Recovery then
         Recovered := Recovered + 1;
         Ctx.Data.Recovery := Recovered;
      end if;
      Last_Serial := Last_Serial + 1;
      Ctx.Data.Serial := Last_Serial;
      Live.Append (Ctx.Data);
      Adi.Texture_Cache.Set_Budget
        (Ctx.Data.Textures, Default_Texture_Budget);
   end Create;

   function Recoveries return Natural is (Recovered);

   function Recovery (Ctx : Render_Context) return Natural is
     (if Ctx.Data = null then 0 else Ctx.Data.Recovery);

   -------------------
   -- Texture cache --
   -------------------

   function Find_Texture
     (Ctx : Render_Context;
      Key : Adi.Texture_Cache.Texture_Key)
      return Adi.Texture_Cache.Texture_Handle
   is (if Ctx.Data = null then Adi.Texture_Cache.Null_Texture
       else Adi.Texture_Cache.Find (Ctx.Data.Textures, Key));

   function Is_Valid_Texture
     (Ctx : Render_Context;
      H   : Adi.Texture_Cache.Texture_Handle) return Boolean
   is (Ctx.Data /= null
       and then Adi.Texture_Cache.Is_Valid (Ctx.Data.Textures, H));

   function Store_Texture
     (Ctx        : in out Render_Context;
      Key        : Adi.Texture_Cache.Texture_Key;
      Texture    : SDL_Texture_Ptr;
      Width      : Natural;
      Height     : Natural;
      Bytes      : Adi.Texture_Cache.Texture_Charge;
      Build_Time : Adi.Clock.Time_Span;
      Group      : access Adi.Texture_Cache.Texture_Group'Class := null)
      return Adi.Texture_Cache.Texture_Handle
   is (if Ctx.Data = null then Adi.Texture_Cache.Null_Texture
       else Adi.Texture_Cache.Store
              (Ctx.Data.Textures, Key, Texture, Width, Height, Bytes,
               Build_Time, Group));

   function Borrow_Texture
     (Ctx : in out Render_Context;
      H   : Adi.Texture_Cache.Texture_Handle)
      return Adi.Texture_Cache.Texture_Ref
   is (if Ctx.Data = null then Adi.Texture_Cache.Null_Borrow
       else Adi.Texture_Cache.Borrow (Ctx.Data.Textures, H));

   procedure Clear_Textures (Ctx : in out Render_Context) is
   begin
      if Ctx.Data /= null then
         Adi.Texture_Cache.Clear (Ctx.Data.Textures);
      end if;
   end Clear_Textures;

   -------------------
   -- Advance_Frame --
   -------------------

   procedure Advance_Frame (Ctx : in out Render_Context) is
   begin
      if Ctx.Data /= null then
         Adi.Texture_Cache.Advance_Frame (Ctx.Data.Textures);
      end if;
   end Advance_Frame;

   procedure Set_Texture_Budget
     (Ctx : in out Render_Context; Bytes : Adi.Texture_Cache.Byte_Count) is
   begin
      if Ctx.Data /= null then
         Adi.Texture_Cache.Set_Budget (Ctx.Data.Textures, Bytes);
      end if;
   end Set_Texture_Budget;

   function Get_Texture_Stats (Ctx : Render_Context) return Texture_Stats is
   begin
      if Ctx.Data = null then
         return (others => <>);
      end if;
      return (Budget     => Adi.Texture_Cache.Budget (Ctx.Data.Textures),
              Bytes_Used => Adi.Texture_Cache.Bytes_Used (Ctx.Data.Textures),
              Peak_Bytes =>
                Adi.Texture_Cache.Peak_Bytes_Used (Ctx.Data.Textures),
              Idle_Bytes =>
                Adi.Texture_Cache.Idle_Bytes_Used (Ctx.Data.Textures),
              Count      => Adi.Texture_Cache.Count (Ctx.Data.Textures),
              Frames     => Adi.Texture_Cache.Frames (Ctx.Data.Textures),
              By_Kind    =>
                Adi.Texture_Cache.Statistics (Ctx.Data.Textures));
   end Get_Texture_Stats;

   -------------
   -- Destroy --
   -------------

   procedure Destroy (Ctx : in out Render_Context) is
   begin
      if Ctx.Data = null then
         return;
      end if;

      --  SDL_ttf requires a text gone before its engine.
      for T of Ctx.Data.Texts loop
         TTF_DestroyText (T);
      end loop;
      Ctx.Data.Texts.Clear;

      declare
         I : constant Data_Vectors.Extended_Index := Live.Find_Index (Ctx.Data);
      begin
         if I /= Data_Vectors.No_Index then
            Live.Delete (I);
         end if;
      end;

      if Ctx.Data.Text_Engine /= null then
         TTF_DestroyRendererTextEngine (Ctx.Data.Text_Engine);
         Ctx.Data.Text_Engine := null;
      end if;

      --  Finalizes the texture cache, which destroys the textures it holds.
      --  The caller must not have destroyed the renderer yet: these textures
      --  belong to it.
      Free (Ctx.Data);
   end Destroy;

   ------------------
   -- Get_Renderer --
   ------------------

   --  Returns null once destroyed rather than raising; Get_Text_Engine still raises after teardown.
   function Get_Renderer
     (Ctx : Render_Context) return SDL_Renderer_Ptr
   is (if Ctx.Data = null then null else Ctx.Data.Renderer);

   function Get_Device
     (Ctx : Render_Context) return Adi.Render_Device.Device_Access
   is (if Ctx.Data = null then null else Ctx.Data.Device'Unchecked_Access);

   ---------------------
   -- Get_Text_Engine --
   ---------------------

   function Get_Text_Engine
     (Ctx : in out Render_Context)
      return TTF_TextEngine_Access
   is
   begin
      if Ctx.Data.Text_Engine = null then
         Ctx.Data.Text_Engine :=
           TTF_CreateRendererTextEngine (Ctx.Data.Renderer);
      end if;
      return Ctx.Data.Text_Engine;
   end Get_Text_Engine;

   ------------------
   -- Text objects --
   ------------------

   function Is_Empty (Text : Cached_Text) return Boolean is
     (Text.Object = null);

   function Text_Object
     (Ctx  : Render_Context;
      Text : Cached_Text) return TTF_Text_Access
   is (if Ctx.Data /= null and then Text.Owner = Ctx.Data.Serial
       then Text.Object else null);

   function Create_Text
     (Ctx     : in out Render_Context;
      Font    : TTF_Font_Access;
      Content : String) return Cached_Text
   is
      Engine : constant TTF_TextEngine_Access := Get_Text_Engine (Ctx);
      Obj    : TTF_Text_Access := null;

      procedure Create
        (Text : Interfaces.C.Strings.chars_ptr; Length : Interfaces.C.size_t) is
      begin
         Obj := TTF_CreateText (Engine, Font, Text, Length);
      end Create;
   begin
      if Engine = null then
         return No_Text;
      end if;
      Adi.C_Text.With_Text (Content, Create'Access);
      if Obj = null then
         return No_Text;
      end if;
      begin
         Ctx.Data.Texts.Insert (Obj);
      exception
         when others =>
            TTF_DestroyText (Obj);
            raise;
      end;
      return (Object => Obj, Owner => Ctx.Data.Serial);
   end Create_Text;

   procedure Release_Text (Text : in out Cached_Text) is
      D : Render_Data_Access;
   begin
      if Text.Object /= null then
         D := Find_Live (Text.Owner);
         --  Its context gone, the object went with it.
         if D /= null and then D.Texts.Contains (Text.Object) then
            D.Texts.Delete (Text.Object);
            TTF_DestroyText (Text.Object);
         end if;
      end if;
      Text := No_Text;
   end Release_Text;

   function Get_Scroll_X (Ctx : Render_Context) return Float is
   begin
      return Ctx.Scroll_X;
   end Get_Scroll_X;

   procedure Set_Scroll_X (Ctx : in out Render_Context; Value : Float) is
   begin
      Ctx.Scroll_X := Value;
   end Set_Scroll_X;

   function Get_Scroll_Y (Ctx : Render_Context) return Float is
   begin
      return Ctx.Scroll_Y;
   end Get_Scroll_Y;

   procedure Set_Scroll_Y (Ctx : in out Render_Context; Value : Float) is
   begin
      Ctx.Scroll_Y := Value;
   end Set_Scroll_Y;

end Adi.Render;
