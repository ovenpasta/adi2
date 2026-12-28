--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL;
with Adi.SDL.Render;
with Adi.SDL.TTF;
with Adi.SDL.TTF.TextEngine;
with Adi.Clock;
with Adi.Render_Device;
with Adi.Texture_Cache;

package Adi.Render is

   type Render_Context is limited private;
   type Render_Context_Access is access all Render_Context;

   procedure Create
     (Ctx      : in out Render_Context;
      Renderer : Adi.SDL.Render.SDL_Renderer_Ptr;
      --  In place of one whose graphics device was reset or lost
      Recovery : Boolean := False);

   procedure Destroy (Ctx : in out Render_Context);

   --  Contexts created for a Recovery so far, and that count as Ctx was,
   --  0 when it was not for one. A texture an application made at a lower
   --  count is not on Ctx's device.
   function Recoveries return Natural;
   function Recovery (Ctx : Render_Context) return Natural;

   function Get_Renderer
     (Ctx : Render_Context) return Adi.SDL.Render.SDL_Renderer_Ptr;

   --  What draws Ctx's pixels; null once Ctx is destroyed.
   function Get_Device
     (Ctx : Render_Context) return Adi.Render_Device.Device_Access;

   ---------------------------------------------------------------------------
   --  Texture cache
   ---------------------------------------------------------------------------

   --  One texture cache per Render_Context. Default_Texture_Budget bounds the
   --  idle textures kept for reuse, never what the scene draws.
   Default_Texture_Budget : constant Adi.Texture_Cache.Byte_Count :=
     Adi.Texture_Cache.Byte_Count (64 * 1024 * 1024);

   --  Find, Store, Borrow and Is_Valid refuse a handle from another
   --  Render_Context.
   function Find_Texture
     (Ctx : Render_Context;
      Key : Adi.Texture_Cache.Texture_Key)
      return Adi.Texture_Cache.Texture_Handle;

   function Is_Valid_Texture
     (Ctx : Render_Context;
      H   : Adi.Texture_Cache.Texture_Handle) return Boolean;

   function Store_Texture
     (Ctx        : in out Render_Context;
      Key        : Adi.Texture_Cache.Texture_Key;
      Texture    : Adi.SDL.Render.SDL_Texture_Ptr;
      Width      : Natural;
      Height     : Natural;
      Bytes      : Adi.Texture_Cache.Texture_Charge;
      Build_Time : Adi.Clock.Time_Span;
      --  The lifetime this texture shares with others, if any.
      Group      : access Adi.Texture_Cache.Texture_Group'Class := null)
      return Adi.Texture_Cache.Texture_Handle;

   --  Safe to hold across the context's destruction: the borrow keeps the
   --  bookkeeping alive on its own, and reports a null texture once the
   --  renderer that owned it has gone. Borrowing from a context that is
   --  already destroyed yields the same empty borrow rather than raising,
   --  as looking one up there yields no handle.
   function Borrow_Texture
     (Ctx : in out Render_Context;
      H   : Adi.Texture_Cache.Texture_Handle)
      return Adi.Texture_Cache.Texture_Ref;

   procedure Clear_Textures (Ctx : in out Render_Context);

   --  Call once per frame that is actually drawn. Entries are ranked partly
   --  by how long since they were last used, and counting frames nobody
   --  rendered would age them for time the program spent idle.
   procedure Advance_Frame (Ctx : in out Render_Context);

   procedure Set_Texture_Budget
     (Ctx : in out Render_Context; Bytes : Adi.Texture_Cache.Byte_Count);

   type Texture_Stats is record
      Budget     : Adi.Texture_Cache.Byte_Count := 0;
      Bytes_Used : Adi.Texture_Cache.Byte_Count := 0;
      Peak_Bytes : Adi.Texture_Cache.Byte_Count := 0;
      --  What the budget is compared against.
      Idle_Bytes : Adi.Texture_Cache.Byte_Count := 0;
      Count      : Natural := 0;
      Frames     : Adi.Texture_Cache.Frame_Count := 0;
      --  What each producer costs and how often the budget bit for it.
      By_Kind    : Adi.Texture_Cache.Kind_Stats_Array := [others => <>];
   end record;

   function Get_Texture_Stats (Ctx : Render_Context) return Texture_Stats;

   --  Created lazily on first call.
   function Get_Text_Engine
     (Ctx : in out Render_Context)
      return Adi.SDL.TTF.TextEngine.TTF_TextEngine_Access;

   ---------------------------------------------------------------------------
   --  Text objects
   ---------------------------------------------------------------------------

   --  A TTF_Text made with one context's text engine, and that context.
   --  The context destroys the ones still held when it is destroyed,
   --  before its engine. Held past that, or met in another context, one
   --  answers null from Text_Object and never reaches SDL again.
   type Cached_Text is private;
   No_Text : constant Cached_Text;

   function Is_Empty (Text : Cached_Text) return Boolean;

   --  The object, when Ctx made Text; null otherwise.
   function Text_Object
     (Ctx  : Render_Context;
      Text : Cached_Text) return Adi.SDL.TTF.TextEngine.TTF_Text_Access;

   --  Made with Ctx's text engine, of Content to its first NUL; No_Text
   --  when SDL refuses.
   function Create_Text
     (Ctx     : in out Render_Context;
      Font    : Adi.SDL.TTF.TTF_Font_Access;
      Content : String) return Cached_Text;

   --  Destroys the object while the context that made it lives; Text is
   --  empty after.
   procedure Release_Text (Text : in out Cached_Text);

   --  Accumulated from parent scrollable containers.
   function Get_Scroll_X (Ctx : Render_Context) return Float;
   procedure Set_Scroll_X (Ctx : in out Render_Context; Value : Float);
   function Get_Scroll_Y (Ctx : Render_Context) return Float;
   procedure Set_Scroll_Y (Ctx : in out Render_Context; Value : Float);

private
   --  Never reused, so a context made later is not taken for one gone.
   type Context_Serial is mod 2 ** 64;

   type Cached_Text is record
      Object : Adi.SDL.TTF.TextEngine.TTF_Text_Access := null;
      Owner  : Context_Serial := 0;
   end record;

   No_Text : constant Cached_Text := (Object => null, Owner => 0);

   type Render_Data;
   type Render_Data_Access is access Render_Data;

   type Render_Context is limited record
      Data     : Render_Data_Access;
      Scroll_X : Float := 0.0;
      Scroll_Y : Float := 0.0;
   end record;

end Adi.Render;
