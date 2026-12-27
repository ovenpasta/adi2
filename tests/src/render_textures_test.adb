pragma Ada_2022;

with Ada.Environment_Variables;
with Ada.Numerics.Elementary_Functions;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Interfaces;
with Interfaces.C.Strings;
with Adi.SDL;             use Adi.SDL;
with Adi.SDL.Events;
with Adi.SDL.Render;      use Adi.SDL.Render;
with Adi.SDL.Surface;     use Adi.SDL.Surface;
with Adi.SDL.TTF;
with Adi.SDL.Video;
with Adi.SDL.PixelFormat; use Adi.SDL.PixelFormat;
with Adi.Build_Target;
with Adi.Clock;
with Adi.Core;            use Adi.Core;
with Adi.CSS_Styles;      use Adi.CSS_Styles;
with Adi.Image;
with Adi.Image.Testing;
with Adi.Render;
with Adi.Shadow;
with Adi.Texture_Cache;
with Adi.Widget;          use Adi.Widget;
with Adi.Widget.Box;
with Adi.Widget.Dialog;
with Adi.Widget.Html_View;
with Adi.Widget.Image;
with Adi.Widget.Texture_View;
with Adi.Widget_Styles;   use Adi.Widget_Styles;
with Adi.Window;
with Test_Support;        use Test_Support;

--  The texture cache belongs to a render context, because the textures in
--  it belong to that context's renderer. This covers the wiring: that a
--  context has a cache with a budget, that only drawn frames age it, and
--  that two windows hold two independent caches rather than sharing one.
--
--  Box shadows are the cache's first real producer, so the last sections
--  drive the widget render path and read the cache back through the
--  context: what the shape of a shadow costs, that drawing it twice builds
--  it once, and what a budget too small for two of them does.
--
--  No driver here resets its device, so the last sections push the events
--  SDL sends when one does: they show what Adi rebuilds, not what a
--  backend leaves behind.

procedure Render_Textures_Test is

   use type Adi.Texture_Cache.Byte_Count;
   use type Adi.Texture_Cache.Frame_Count;
   use type Adi.Texture_Cache.Texture_Handle;
   use type Adi.Image.Image_Handle;

   Q : constant Character := '"';

   MB : constant Adi.Texture_Cache.Byte_Count := 1024 * 1024;

   Fixture_SVG : constant String :=
     "<svg xmlns=" & Q & "http://www.w3.org/2000/svg" & Q
     & " width=" & Q & "16" & Q & " height=" & Q & "16" & Q & ">"
     & "<rect width=" & Q & "16" & Q & " height=" & Q & "16" & Q & "/>"
     & "</svg>";

   Canvas   : SDL_Surface_Ptr;
   Renderer : SDL_Renderer_Ptr;

   function Shadow_Key (N : Natural) return Adi.Texture_Cache.Texture_Key is
     ((Kind => Adi.Texture_Cache.Shadow_Texture, Extent_A => N,
       others => <>));

   function New_Texture return SDL_Texture_Ptr is
      Surf : constant SDL_Surface_Ptr :=
        SDL_CreateSurface (4, 4, SDL_PIXELFORMAT_RGBA32);
      Tex  : SDL_Texture_Ptr;
   begin
      Tex := SDL_CreateTextureFromSurface (Renderer, Surf);
      SDL_DestroySurface (Surf);
      return Tex;
   end New_Texture;

   ---------------------------------------------------------------------------

   procedure Test_Context_Owns_A_Cache is
      Ctx : Adi.Render.Render_Context;
   begin
      Section ("a context owns a cache");

      Adi.Render.Create (Ctx, Renderer);

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Budget
                = Adi.Render.Default_Texture_Budget,
              "A new context should start at the default budget");

      --  One cache per context, not one per call: a handle from an earlier
      --  store has to resolve against a later lookup.
      declare
         H : constant Adi.Texture_Cache.Texture_Handle :=
           Adi.Render.Store_Texture
             (Ctx,
              Key    => Shadow_Key (4),
              Texture => New_Texture,
              Width => 4, Height => 4, Bytes => 64,
              Build_Time => Adi.Clock.Microseconds (100));
      begin
         Assert (Adi.Render.Is_Valid_Texture (Ctx, H),
                 "A handle should still resolve through a later lookup of"
                 & " the same context's cache");
         Assert (Adi.Render.Find_Texture (Ctx, Shadow_Key (4)) = H,
                 "and the key it was stored under should find it");
         Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
                 "and the entry should be resident");
      end;

      Adi.Render.Destroy (Ctx);
   end Test_Context_Owns_A_Cache;

   ---------------------------------------------------------------------------

   --  Destroying a context has to release the textures it holds, and has to
   --  do it while the renderer that owns them is still alive. A borrow held
   --  across the destruction is what makes that observable: the borrow keeps
   --  the bookkeeping alive, so its region can still be read afterwards, and
   --  the texture it names is gone.
   procedure Test_Destroy_Releases_Textures is
      Ctx : Adi.Render.Render_Context;
      H   : Adi.Texture_Cache.Texture_Handle;
   begin
      Section ("destroying a context releases its textures");

      Adi.Render.Create (Ctx, Renderer);
      H := Adi.Render.Store_Texture
             (Ctx, Shadow_Key (7), New_Texture,
              Width => 4, Height => 4, Bytes => 64,
              Build_Time => Adi.Clock.Microseconds (100));

      declare
         Ref : constant Adi.Texture_Cache.Texture_Ref :=
           Adi.Render.Borrow_Texture (Ctx, H);
      begin
         Assert (Ref.Texture /= null,
                 "A borrow taken while the context lives should name a"
                 & " texture");

         Adi.Render.Destroy (Ctx);

         Assert (Ref.Texture = null,
                 "Destroying a context should destroy its textures, even one"
                 & " a draw is holding: they belong to the renderer, which"
                 & " goes next");
         Assert (Ref.Width = 4 and then Ref.Height = 4,
                 "and the borrow should still be readable, so ending it"
                 & " touches live bookkeeping");
      end;

      Assert (not Adi.Render.Is_Valid_Texture (Ctx, H),
              "A handle into a destroyed context should resolve to nothing");

      --  Borrowing from a context that is already gone must behave like
      --  borrowing a stale handle, not raise: a caller that checks the
      --  region it gets back is checking the same thing either way.
      declare
         Late : constant Adi.Texture_Cache.Texture_Ref :=
           Adi.Render.Borrow_Texture (Ctx, H);
      begin
         Assert (Late.Texture = null,
                 "Borrowing from a destroyed context should yield an empty"
                 & " borrow rather than raising");
         Assert (Late.Width = 0 and then Late.Height = 0,
                 "and that borrow should describe nothing");
      end;

      --  Everything else here tolerates a destroyed context, and the
      --  renderer has to as well: Adi.Image reaches it through this on the
      --  way to a lease, and promises a null result rather than an
      --  exception.
      Assert (Adi.Render.Get_Renderer (Ctx) = null,
              "A destroyed context should report no renderer");
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 0,
              "and hold nothing");
   end Test_Destroy_Releases_Textures;

   ---------------------------------------------------------------------------

   procedure Test_Advance_Frame_Threads_Through is
      Ctx : Adi.Render.Render_Context;
   begin
      Section ("advancing a context advances its cache");

      Adi.Render.Create (Ctx, Renderer);

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Frames = 0,
              "A new context should have drawn nothing");

      for I in 1 .. 5 loop
         Adi.Render.Advance_Frame (Ctx);
      end loop;

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Frames = 5,
              "Each advance should reach the cache");

      Adi.Render.Destroy (Ctx);
   end Test_Advance_Frame_Threads_Through;

   ---------------------------------------------------------------------------

   procedure Test_Window_Budget_Is_Per_Window is
      A, B : Adi.Window.Window_Handle;
   begin
      Section ("each window carries its own budget");

      A := Adi.Window.Create_Window_Handle ("Textures A", (160.0, 120.0));
      B := Adi.Window.Create_Window_Handle ("Textures B", (160.0, 120.0));

      Assert (Adi.Window.Get_Texture_Stats (A).Budget
                = Adi.Render.Default_Texture_Budget,
              "A new window should start at the default budget");

      Adi.Window.Set_Texture_Budget (A, 8 * MB);

      Assert (Adi.Window.Get_Texture_Stats (A).Budget = 8 * MB,
              "Setting a window's budget should take effect");
      Assert (Adi.Window.Get_Texture_Stats (B).Budget
                = Adi.Render.Default_Texture_Budget,
              "and must not reach another window: two renderers cannot"
              & " share a texture, so they cannot share a cache");

      Adi.Window.Destroy (A);
      Adi.Window.Destroy (B);
   end Test_Window_Budget_Is_Per_Window;

   ---------------------------------------------------------------------------

   procedure Test_Only_Drawn_Frames_Age_The_Cache is
      W : Adi.Window.Window_Handle;
   begin
      Section ("idle ticks do not age the cache");

      W := Adi.Window.Create_Window_Handle ("Textures Idle", (160.0, 120.0));

      --  Nothing is dirty in an empty window, so ask for the frame that
      --  the rest of this measures against.
      declare
         Ref : constant Adi.Window.Window_Ref := Adi.Window.Borrow (W);
      begin
         Adi.Window.Request_Redraw (Ref.Ptr.all);
      end;
      Adi.Window.Render (W);

      declare
         Drawn : constant Adi.Texture_Cache.Frame_Count :=
           Adi.Window.Get_Texture_Stats (W).Frames;
      begin
         Assert (Drawn > 0, "A drawn frame should advance the cache");

         --  Nothing has changed, so these ticks draw nothing.
         for I in 1 .. 20 loop
            Adi.Window.Render (W);
         end loop;

         Assert (Adi.Window.Get_Texture_Stats (W).Frames = Drawn,
                 "Ticks that draw nothing must not age entries that had no"
                 & " chance to be used");

         --  A frame that does draw resumes counting.
         declare
            Ref : constant Adi.Window.Window_Ref := Adi.Window.Borrow (W);
         begin
            Adi.Window.Request_Redraw (Ref.Ptr.all);
         end;
         Adi.Window.Render (W);

         Assert (Adi.Window.Get_Texture_Stats (W).Frames > Drawn,
                 "and a frame that is drawn should count again");
      end;

      Adi.Window.Destroy (W);
   end Test_Only_Drawn_Frames_Age_The_Cache;

   ---------------------------------------------------------------------------
   --  Raster images through the lease path
   ---------------------------------------------------------------------------

   --  Scale mode is texture state, so it identifies a raster texture just
   --  as it does an SVG one. Holding the first lease is what makes this
   --  discriminate: the entry stays pinned, so a texture built for the
   --  second mode has to be a distinct live one rather than an address
   --  that happens to be reused.
   procedure Test_Raster_Scale_Mode_Is_Keyed is
      Ctx  : Adi.Render.Render_Context;
      Surf : constant SDL_Surface_Ptr :=
        SDL_CreateSurface (8, 8, SDL_PIXELFORMAT_RGBA32);
      Own  : Adi.Image.Image_Owner;
      Img  : Adi.Image.Image_Handle;
   begin
      Section ("a raster's scale mode identifies its texture");

      Adi.Render.Create (Ctx, Renderer);
      Own := Adi.Image.Create_From_Surface (Surf);
      Img := Adi.Image.To_Handle (Own);
      Assert (Adi.Image.Is_Owned (Own),
              "a surface makes a raster image");

      if Adi.Image.Is_Valid (Img) then
         declare
            Linear : constant Adi.Texture_Cache.Texture_Ref :=
              Adi.Image.Acquire_Texture (Img, Ctx, 8.0, 8.0);
         begin
            Assert (Linear.Texture /= null,
                    "a raster leases under the default mode");

            Adi.Image.Set_Scale_Mode (Img, Adi.Image.Scale_Nearest);

            declare
               Nearest : constant Adi.Texture_Cache.Texture_Ref :=
                 Adi.Image.Acquire_Texture (Img, Ctx, 8.0, 8.0);
            begin
               Assert (Nearest.Texture /= null,
                       "and under another mode");
               Assert (Nearest.Texture /= Linear.Texture,
                       "which must be a separate texture: a raster's scale"
                       & " mode is part of what identifies it, as an SVG's"
                       & " is");

               --  A raster does not vary with the requested size, so a
               --  different one leases the entry already held. The lease
               --  above is still open, so a rebuild would have to be a
               --  distinct live texture.
               declare
                  Bigger : constant Adi.Texture_Cache.Texture_Ref :=
                    Adi.Image.Acquire_Texture (Img, Ctx, 64.0, 40.0);
               begin
                  Assert (Bigger.Texture = Nearest.Texture,
                          "another requested size should lease the raster"
                          & " already held, not rasterise one");
               end;
            end;
         end;

         Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 2,
                 "so two modes leave two entries, and the second size adds"
                 & " no third");
         Assert (Adi.Render.Get_Texture_Stats (Ctx).Bytes_Used
                   = 2 * 8 * 8 * 4,
                 "each charged the eight-by-eight surface it uploaded");

         Adi.Image.Release (Own);
      end if;

      Adi.Render.Destroy (Ctx);
   end Test_Raster_Scale_Mode_Is_Keyed;

   ---------------------------------------------------------------------------
   --  Box shadows through the widget render path
   ---------------------------------------------------------------------------

   --  Blur and corner radius are the whole of a shadow's shape, so they are
   --  the whole of its key. Everything else about a shadow -- its colour,
   --  its offset, the widget it belongs to -- is applied when it is drawn.
   function Shadowed_Box
     (Blur_Px, Radius_Px, Spread_Px : Float)
      return Adi.Widget.Box.Box_Handle
   is
      B     : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle (40.0, 40.0, 60.0, 60.0);
      Rules : Style_Rules;
   begin
      Rules.Background_Color := Set_Bg (RGBA (255, 255, 255, 1.0));
      Rules.Border_Radius := Set (Radius (Px (Radius_Px)));
      Rules.Box_Shadow := Set (Shadow (Offset_X => Px (0.0),
                                       Offset_Y => Px (2.0),
                                       Blur     => Px (Blur_Px),
                                       Spread   => Px (Spread_Px),
                                       Color    => RGBA (0, 0, 0, 0.6)));
      Set_Part_Style (Adi.Widget.Box.To_Widget_Handle (B), Main_Part,
                      From (Rules).Build);
      return B;
   end Shadowed_Box;

   procedure Draw_Once
     (Ctx : in out Adi.Render.Render_Context;
      B   : Adi.Widget.Box.Box_Handle)
   is
      H : constant Widget_Handle := Adi.Widget.Box.To_Widget_Handle (B);
   begin
      Layout_Tree (H);
      Adi.Widget.Update (H);
      Adi.Widget.Render_Tree (H, Ctx);
   end Draw_Once;

   procedure Drop (B : Adi.Widget.Box.Box_Handle) is
      H : Widget_Handle := Adi.Widget.Box.To_Widget_Handle (B);
   begin
      Adi.Widget.Destroy (H);
   end Drop;

   --  The key Render_Box_Shadow stores a shadow under. Naming it here is
   --  what lets a test hold a handle into the cache across a draw.
   function Shape_Key (Blur, Radius : Natural)
                       return Adi.Texture_Cache.Texture_Key
   is ((Kind     => Adi.Texture_Cache.Shadow_Texture,
        Extent_A => Blur,
        Extent_B => Radius,
        others   => <>));

   --  What Render_Box_Shadow charges: the generated texture is square, of
   --  the side Adi.Shadow decides, at four bytes a pixel.
   function Shadow_Charge (Blur, Radius : Natural)
                           return Adi.Texture_Cache.Byte_Count
   is
      Geom : constant Adi.Shadow.Geometry :=
        Adi.Shadow.Geometry_For (Blur, Radius);
   begin
      return Adi.Texture_Cache.Byte_Count (Geom.Tex_Size)
             * Adi.Texture_Cache.Byte_Count (Geom.Tex_Size) * 4;
   end Shadow_Charge;

   --  What a render item names is only checked when it is drawn, so the
   --  window between building items and drawing them is where an owner
   --  freeing an image would once have left a pointer into nothing.
   --  An SVG drawn huge is rasterised within the caps, its shape kept.
   procedure Test_SVG_Raster_Is_Capped is
      Ctx : Adi.Render.Render_Context;
      Own : Adi.Image.Image_Owner := Adi.Image.Load_SVG_From_String (Fixture_SVG);
      Img : constant Adi.Image.Image_Handle := Adi.Image.To_Handle (Own);

      procedure Check (W, H : Float; Want_W, Want_H : Natural; Name : String) is
         Ref : constant Adi.Texture_Cache.Texture_Ref :=
           Adi.Image.Acquire_Texture (Img, Ctx, Pixel_Type (W), Pixel_Type (H));
      begin
         Assert (Ref.Texture /= null and then Ref.Width = Want_W and then Ref.Height = Want_H,
                 Name & ": got" & Ref.Width'Image & " x" & Ref.Height'Image);
      end Check;
   begin
      Section ("an SVG rasterises within the size caps");

      Adi.Render.Create (Ctx, Renderer);
      Check (64.0, 32.0, 64, 32, "a small size is kept");
      Check (10.2, 3.5, 11, 4, "a fraction rounds up");
      Check (100_000.0, 50.0, 8192, 4, "the longest side is capped");
      Check (20_000.0, 10_000.0, 5792, 2896, "the area is capped, shape kept");
      Check (1.0E12, 1.0E12, 4096, 4096, "a size past Integer is capped too");
      Check (Float'Last, 10.0, 8192, 1, "the largest Float");
      Check (0.0, -5.0, 1, 1, "nothing is one pixel");
      Adi.Render.Destroy (Ctx);
      Adi.Image.Release (Own);
   end Test_SVG_Raster_Is_Capped;

   procedure Test_Image_Destroyed_Between_Build_And_Draw is
      Ctx : Adi.Render.Render_Context;
      Pic : Adi.Widget.Image.Image_Handle;
      H   : Widget_Handle;
      Own : Adi.Image.Image_Owner :=
        Adi.Image.Load_SVG_From_String (Fixture_SVG);
      Img : constant Adi.Image.Image_Handle := Adi.Image.To_Handle (Own);
   begin
      Section ("an image destroyed after its items are built draws nothing");

      Adi.Render.Create (Ctx, Renderer);
      Assert (Adi.Image.Is_Valid (Img), "the fixture loads");

      Pic := Adi.Widget.Image.Create_Handle (Img);
      H := Adi.Widget.Image.To_Widget_Handle (Pic);
      Adi.Widget.Set_Geometry (H, (0.0, 0.0, 16.0, 16.0));
      Layout_Tree (H);
      Adi.Widget.Update (H);

      --  Drawn once while the image is live, so that the count the stale
      --  case asserts on is one this path is known to reach.
      Adi.Widget.Render_Tree (H, Ctx);
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
              "a live image uploads a texture when its item is drawn");

      --  The item still names the image. The owner lets go here, which
      --  is what a cache invalidation amounts to.
      Adi.Image.Release (Own);
      Assert (not Adi.Image.Is_Owned (Own), "the owner is spent");
      Assert (not Adi.Image.Is_Valid (Img),
              "and the view the item holds went stale with it");

      --  A context of its own, so what the stale draw uploads is counted
      --  rather than confused with what the live draw left behind.
      declare
         Fresh : Adi.Render.Render_Context;
      begin
         Adi.Render.Create (Fresh, Renderer);

         --  Reaching freed storage would show up here rather than as a
         --  failed assertion.
         Adi.Widget.Render_Tree (H, Fresh);

         Assert (Adi.Render.Get_Texture_Stats (Fresh).Count = 0,
                 "Drawing through the stale handle uploads nothing: it"
                 & " resolves to no image, so there is nothing to make a"
                 & " texture of");
         Adi.Render.Destroy (Fresh);
      end;

      Adi.Widget.Destroy (H);
      Adi.Render.Destroy (Ctx);
   end Test_Image_Destroyed_Between_Build_And_Draw;

   procedure Test_Shadow_Is_Cached_And_Charged is
      Ctx : Adi.Render.Render_Context;
      Box : Adi.Widget.Box.Box_Handle;
   begin
      Section ("a drawn shadow is cached at its real size");

      Adi.Render.Create (Ctx, Renderer);
      Box := Shadowed_Box (Blur_Px => 8.0, Radius_Px => 6.0, Spread_Px => 0.0);

      Draw_Once (Ctx, Box);

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
              "Drawing a box shadow should leave its texture in the cache");
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Bytes_Used
                = Shadow_Charge (8, 6),
              "and charge it the whole texture at four bytes a pixel");

      --  The key is the shape, so the same shape drawn again is the same
      --  entry. Counting entries cannot tell reuse from rebuilding over
      --  the same key -- both leave one. Holding a handle can: a rebuild
      --  retires what it replaces, and the handle stops resolving.
      declare
         Held : constant Adi.Texture_Cache.Texture_Handle :=
           Adi.Render.Find_Texture (Ctx, Shape_Key (8, 6));
      begin
         Assert (Adi.Render.Is_Valid_Texture (Ctx, Held),
                 "The shadow should be findable under its shape");

         Draw_Once (Ctx, Box);

         Assert (Adi.Render.Is_Valid_Texture (Ctx, Held),
                 "Drawing the same shadow again should reuse the entry"
                 & " rather than build over it");
      end;

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
              "and leave exactly one entry");
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Bytes_Used
                = Shadow_Charge (8, 6),
              "charged nothing further for it");

      Drop (Box);
      Adi.Render.Destroy (Ctx);
   end Test_Shadow_Is_Cached_And_Charged;

   --  A radius as large as a float (Tailwind's rounded-full compiles to
   --  3.40282e38px) is clamped to the box like the panel's, half its
   --  smaller side, before it becomes the shadow's shape.
   procedure Test_Huge_Radius_Is_Clamped is
      Ctx : Adi.Render.Render_Context;
      Box : Adi.Widget.Box.Box_Handle;
   begin
      Section ("a radius past the box is clamped to it");

      Adi.Render.Create (Ctx, Renderer);
      Box := Shadowed_Box (Blur_Px => 8.0, Radius_Px => 3.40282E38,
                           Spread_Px => 0.0);

      Draw_Once (Ctx, Box);

      Assert (Adi.Render.Is_Valid_Texture
                (Ctx, Adi.Render.Find_Texture (Ctx, Shape_Key (8, 30))),
              "The shadow of a 60px box with a float-sized radius should"
              & " take radius 30, half its side");

      Drop (Box);
      Adi.Render.Destroy (Ctx);
   end Test_Huge_Radius_Is_Clamped;

   --  A radius past Adi.Shadow.Max_Radius keeps the shadow's shape: the
   --  texture is built for the blur and radius scaled down to fit, and
   --  drawn scaled up.
   procedure Test_Large_Radius_Is_Scaled is
      Ctx   : Adi.Render.Render_Context;
      B     : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle (0.0, 0.0, 4096.0, 4096.0);
      Rules : Style_Rules;
   begin
      Section ("a radius past the texture's cap is drawn scaled");
      Adi.Render.Create (Ctx, Renderer);
      Rules.Background_Color := Set_Bg (RGBA (255, 255, 255, 1.0));
      Rules.Border_Radius := Set (Radius (Px (2048.0)));
      Rules.Box_Shadow := Set (Shadow (Offset_X => Px (0.0), Offset_Y => Px (0.0),
                                       Blur => Px (8.0), Spread => Px (0.0),
                                       Color => RGBA (0, 0, 0, 0.6)));
      Set_Part_Style (Adi.Widget.Box.To_Widget_Handle (B), Main_Part,
                      From (Rules).Build);
      Draw_Once (Ctx, B);
      Assert (Adi.Render.Is_Valid_Texture
                (Ctx, Adi.Render.Find_Texture
                        (Ctx, Shape_Key (4, Adi.Shadow.Max_Radius))),
              "A 4096px circle's shadow should be built for radius"
              & " Max_Radius and blur 4, half its own");
      Drop (B);
      Adi.Render.Destroy (Ctx);
   end Test_Large_Radius_Is_Scaled;

   procedure Test_Distinct_Shapes_Are_Distinct_Entries is
      Ctx : Adi.Render.Render_Context;
      A, B, C : Adi.Widget.Box.Box_Handle;
   begin
      Section ("each shadow shape is its own entry");

      Adi.Render.Create (Ctx, Renderer);

      --  Same radius, different blur.
      A := Shadowed_Box (Blur_Px => 4.0, Radius_Px => 6.0, Spread_Px => 0.0);
      --  Same blur, different radius.
      B := Shadowed_Box (Blur_Px => 4.0, Radius_Px => 14.0, Spread_Px => 0.0);
      --  Same shape as A, different spread: spread moves and grows the
      --  destination rectangle, it does not change the texture.
      C := Shadowed_Box (Blur_Px => 4.0, Radius_Px => 6.0, Spread_Px => 3.0);

      Draw_Once (Ctx, A);
      Draw_Once (Ctx, B);

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 2,
              "Blur and radius each identify a shadow, so two shapes should"
              & " occupy two entries");
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Bytes_Used
                = Shadow_Charge (4, 6) + Shadow_Charge (4, 14),
              "charged as the sum of both textures");

      Draw_Once (Ctx, C);

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 2,
              "Spread is not part of a shadow's texture, so it should not"
              & " produce a third entry");

      Drop (A);
      Drop (B);
      Drop (C);
      Adi.Render.Destroy (Ctx);
   end Test_Distinct_Shapes_Are_Distinct_Entries;

   procedure Test_Budget_Retains_Idle_Shadows is
      Ctx : Adi.Render.Render_Context;
      A, B : Adi.Widget.Box.Box_Handle;
   begin
      Section ("the budget retains idle shadows, not drawn ones");

      Adi.Render.Create (Ctx, Renderer);

      A := Shadowed_Box (Blur_Px => 4.0, Radius_Px => 6.0, Spread_Px => 0.0);
      B := Shadowed_Box (Blur_Px => 12.0, Radius_Px => 6.0, Spread_Px => 0.0);

      --  Room to retain one shadow that nothing is drawing any more.
      Adi.Render.Set_Texture_Budget (Ctx, Shadow_Charge (12, 6));

      Draw_Once (Ctx, A);
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
              "The first shadow should be resident");

      --  Both drawn in the same frame: both are in the scene, so both
      --  stay even though together they exceed the budget. Evicting
      --  either would rebuild it on the next frame that drew it.
      Draw_Once (Ctx, B);
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 2,
              "Two shadows the frame is drawing should both be resident,"
              & " whatever the budget retains");

      --  Now stop drawing them and let the frames pass. Both fall out of
      --  the scene, and the budget keeps only what it has room for.
      for I in 1 .. 3 loop
         Adi.Render.Advance_Frame (Ctx);
      end loop;

      Assert (Adi.Render.Get_Texture_Stats (Ctx).Count = 1,
              "Once nothing is drawing them, the budget should retain one");
      Assert (Adi.Render.Get_Texture_Stats (Ctx).Bytes_Used
                <= Shadow_Charge (12, 6),
              "and idle residency should be inside the budget");

      Drop (A);
      Drop (B);
      Adi.Render.Destroy (Ctx);
   end Test_Budget_Retains_Idle_Shadows;

   ---------------------------------------------------------------------------
   --  An outer shadow shows only outside the border edge (CSS Backgrounds 3,
   --  7.1).
   ---------------------------------------------------------------------------

   procedure Test_Shadow_Is_Outside_The_Box is
      Side : constant := 140;
      subtype Pixel is Natural range 0 .. Side - 1;
      type Darkness is array (Pixel, Pixel) of Natural;  --  Y, X; 0 white

      Black       : constant Color_Value := RGBA (0, 0, 0, 1.0);
      Transparent : constant Color_Value := RGBA (0, 0, 0, 0.0);

      --  A box at At_X, At_X on white, in shades of grey
      function Drawn
        (Background : Color_Value;
         Radius_Px  : Float;
         Border_Px  : Float := 0.0;
         At_X       : Float := 40.0;
         Offset     : Float := 0.0;
         Blur       : Float := 0.0;
         Spread     : Float := 0.0;
         Box_Px     : Pixel_Type := 60.0) return Darkness
      is
         Surface : constant SDL_Surface_Ptr :=
           SDL_CreateSurface (Side, Side, SDL_PIXELFORMAT_RGBA32);
         Target  : constant SDL_Renderer_Ptr :=
           SDL_CreateSoftwareRenderer (Surface);
         Ctx     : Adi.Render.Render_Context;
         Box     : constant Adi.Widget.Box.Box_Handle :=
           Adi.Widget.Box.Create_Handle
             (Pixel_Type (At_X), Pixel_Type (At_X), Box_Px, Box_Px);
         Rules   : Style_Rules;
         Result  : Darkness;
      begin
         Rules.Background_Color := Set_Bg (Background);
         Rules.Border_Radius := Set (Radius (Px (Radius_Px)));
         if Border_Px > 0.0 then
            Rules.Border_Width := Set (Border_Width (Px (Border_Px)));
            Rules.Border_Style := Set (Border_Style (Solid));
            Rules.Border_Color := Set (Border_Color (Black));
         end if;
         Rules.Box_Shadow := Set (Shadow (Offset_X => Px (Offset),
                                          Offset_Y => Px (Offset),
                                          Blur     => Px (Blur),
                                          Spread   => Px (Spread),
                                          Color    => Black));
         Set_Part_Style (Adi.Widget.Box.To_Widget_Handle (Box), Main_Part,
                         From (Rules).Build);
         Adi.Render.Create (Ctx, Target);
         SDL_Assert (SDL_SetRenderDrawColor (Target, 255, 255, 255, 255),
                     "SDL_SetRenderDrawColor");
         SDL_Assert (SDL_RenderClear (Target), "SDL_RenderClear");
         Draw_Once (Ctx, Box);
         SDL_Assert (SDL_FlushRenderer (Target), "SDL_FlushRenderer");
         declare
            Bytes : constant array (0 .. Integer (Surface.pitch) * Side - 1)
              of Interfaces.Unsigned_8
              with Import, Address => Surface.pixels;
         begin
            for Y in Pixel loop
               for X in Pixel loop
                  Result (Y, X) :=
                    255 - Natural (Bytes (Y * Integer (Surface.pitch) + 4 * X));
               end loop;
            end loop;
         end;
         Drop (Box);
         Adi.Render.Destroy (Ctx);
         SDL_DestroyRenderer (Target);
         SDL_DestroySurface (Surface);
         return Result;
      end Drawn;

      --  In or beside the square of a corner, where the shadow fades row by
      --  row. SDL's software renderer takes the rows' ends to whole pixels, so
      --  they are held to that.
      function In_Corner (Y, X : Pixel; Radius_Px : Float) return Boolean is
        (Radius_Px > 0.0
         and then X in 39 .. 100 and then Y in 39 .. 100
         and then X not in 56 .. 83 and then Y not in 56 .. 83);

      --  How far a pixel's centre is outside the box's edge, less than
      --  zero within it
      function Outside (Y, X : Pixel; At_X, Radius_Px : Float) return Float is
         package Math renames Ada.Numerics.Elementary_Functions;
         function Past (P : Pixel) return Float is
           (abs (Float (P) + 0.5 - At_X - 30.0) - 30.0 + Radius_Px);
         DX : constant Float := Past (X);
         DY : constant Float := Past (Y);
      begin
         return Math.Sqrt (Float'Max (DX, 0.0) ** 2 + Float'Max (DY, 0.0) ** 2)
           + Float'Min (0.0, Float'Max (DX, DY)) - Radius_Px;
      end Outside;
   begin
      Section ("an outer shadow is drawn outside the border edge only");

      --  Near, then far enough out for the box to leave a sliver of the
      --  grid's middle
      for Case_No in 0 .. 3 loop
         declare
            R      : constant Float := 16.0 * Float (Case_No mod 2);
            Offset : constant Float := (if Case_No < 2 then 4.0 else 18.0);
            Open   : constant Darkness :=
              Drawn (Transparent, R, Offset => Offset, Blur => 5.0);
            Filled : constant Darkness :=
              Drawn (RGBA (255, 255, 255, 1.0), R, Offset => Offset,
                     Blur => 5.0);
            Within, Beyond, Near : Natural := 0;
         begin
            for Y in Pixel loop
               for X in Pixel loop
                  if In_Corner (Y, X, R) then
                     if Outside (Y, X, 40.0, R) < -1.5 then
                        Within := Natural'Max (Within, Open (Y, X));
                     elsif Outside (Y, X, 40.0, R) > 1.5 then
                        Near := Natural'Max
                          (Near, abs (Open (Y, X) - Filled (Y, X)));
                     end if;
                  elsif Outside (Y, X, 40.0, R) < 0.0 then
                     Within := Natural'Max (Within, Open (Y, X));
                  elsif Outside (Y, X, 40.0, R) > 1.0 then
                     Beyond := Natural'Max
                       (Beyond, abs (Open (Y, X) - Filled (Y, X)));
                  end if;
               end loop;
            end loop;
            Assert (Open (90, 101) > 100, "the shadow should be drawn");
            Assert (Within = 0,
                    "a transparent box should show none of it, case"
                    & Case_No'Image & ":" & Within'Image);
            Assert (Beyond = 0 and then Near <= 30,
                    "and it should be as an opaque box's outside, case"
                    & Case_No'Image & ":" & Beyond'Image & Near'Image);
         end;
      end loop;

      --  Enlarged past the largest texture, the one-pixel rows beside a
      --  corner, whose arc crosses the canvas, are as the ones above them
      declare
         Page  : constant Darkness :=
           Drawn (Transparent, 1100.0, At_X => -277.0, Blur => 60.0,
                  Box_Px => 2200.0);
         Apart : Natural := 0;
      begin
         for Y in Pixel range 1 .. 80 loop
            for X in Pixel range 0 .. 80 - Y loop
               Apart := Natural'Max (Apart, abs (Page (Y, X) - Page (Y - 1, X)));
            end loop;
         end loop;
         Assert (Page (40, 40) in 20 .. 235, "in the blur:" & Page (40, 40)'Image);
         Assert (Apart <= 6, "rows beside a corner should be as the ones above:"
                 & Apart'Image);
      end;

      --  Black on black: whatever is lighter between the box and its
      --  shadow is a seam. A border of one pixel has its own fringe inside,
      --  and SDL's software renderer frays its outline.
      for Border in 0 .. 3 loop
         for Tenths in 0 .. 9 loop
            declare
               At_X : constant Float := 40.0 + Float (Tenths) / 10.0;
               Page : constant Darkness :=
                 Drawn ((if Border > 0 then Transparent else Black), 16.0,
                        Border_Px => Float (Border),
                        At_X => At_X, Spread => 8.0);
               Lightest : Natural := 255;
            begin
               for Y in Pixel loop
                  for X in Pixel loop
                     if Outside (Y, X, At_X, 16.0) in
                       (if Border in 1 .. 2 then 0.0 else -1.5) .. 4.0
                     then
                        Lightest := Natural'Min (Lightest, Page (Y, X));
                     end if;
                  end loop;
               end loop;
               Assert (Lightest >= (if Border = 1 then 240 else 253),
                       "no seam at" & At_X'Image & ", border"
                       & Border'Image & ":" & Lightest'Image);
            end;
         end loop;
      end loop;

      --  A corner's arc ends a rounding error off the side: still no line
      --  is bare within the box
      declare
         Page : constant Darkness := Drawn (Black, 16.0, At_X => 7.0);
         Bare : Natural := 0;
      begin
         for Y in Pixel loop
            for X in Pixel loop
               if Outside (Y, X, 7.0, 16.0) < -1.0 and then Page (Y, X) < 255
               then
                  Bare := Bare + 1;
               end if;
            end loop;
         end loop;
         Assert (Bare = 0, "a filled box should have no bare pixel:" & Bare'Image);
      end;

      --  A sharp shadow of a square box: the L its offset leaves, whole
      declare
         Page  : constant Darkness := Drawn (Transparent, 0.0, Offset => 12.0);
         Wrong : Natural := 0;
      begin
         for Y in Pixel loop
            for X in Pixel loop
               if Page (Y, X) /=
                 (if X in 52 .. 111 and then Y in 52 .. 111
                    and then not (X in 40 .. 99 and then Y in 40 .. 99)
                  then 255 else 0)
               then
                  Wrong := Wrong + 1;
               end if;
            end loop;
         end loop;
         Assert (Wrong = 0, "a sharp shadow should be exact:" & Wrong'Image);
      end;
   end Test_Shadow_Is_Outside_The_Box;

   ---------------------------------------------------------------------------

   procedure Test_Failed_Call_Is_Logged is
      Log  : Ada.Text_IO.File_Type;
      Line : String (1 .. 200);
      Last : Natural := 0;
   begin
      Section ("a failed SDL call is logged, not raised");

      Ada.Text_IO.Create (Log);
      Ada.Text_IO.Set_Output (Log);
      SDL_Assert (SDL_RenderClear (null), "SDL_RenderClear");
      Ada.Text_IO.Set_Output (Ada.Text_IO.Standard_Output);
      if Adi.Build_Target.Platform in Adi.Build_Target.Windows then
         --  Adi.Log appends to this file there.
         Ada.Text_IO.Close (Log);
         Ada.Text_IO.Open (Log, Ada.Text_IO.In_File, "debug.log");
      else
         Ada.Text_IO.Reset (Log, Ada.Text_IO.In_File);
      end if;
      while not Ada.Text_IO.End_Of_File (Log) loop
         Ada.Text_IO.Get_Line (Log, Line, Last);
      end loop;
      Ada.Text_IO.Close (Log);

      Assert (Ada.Strings.Fixed.Index
                (Line (1 .. Last), "SDL_RenderClear failed: Parameter") > 0,
              "the call and SDL's error should be logged: " & Line (1 .. Last));
   end Test_Failed_Call_Is_Logged;

   ---------------------------------------------------------------------------
   --  Graphics device resets
   ---------------------------------------------------------------------------

   package Views renames Adi.Widget.Texture_View;
   package Html renames Adi.Widget.Html_View;
   use type Interfaces.Unsigned_32;
   use type Interfaces.C.int;

   Icon, Photo : Adi.Image.Image_Owner;

   function Load_Asset
     (Self : Html.Html_View_Handle; URI : String) return Html.Asset_Result
   is
      pragma Unreferenced (Self);
   begin
      return (State => Html.Available,
              Image => Adi.Image.To_Handle
                         (if URI = "icon.svg" then Icon else Photo));
   end Load_Asset;

   --  What Adi makes a texture or a text object for, and a gradient and a
   --  mask besides.
   Page : constant String :=
     "<style>body { margin: 8px; font-size: 16px; }"
     & " .s { width: 60px; height: 20px; border-radius: 6px;"
     & " box-shadow: 0 3px 8px rgba(0, 0, 0, 0.6);"
     & " background: linear-gradient(to right, red, blue); }"
     & " .m { width: 30px; height: 30px; background-color: green;"
     & " mask-image: url(icon.svg); mask-size: 20px; }</style>"
     & "<div class='s'></div><p>Some text</p><div class='m'></div>"
     & "<img src='icon.svg' width='24' height='24'><img src='photo.png'>";

   function Sized (W, H : Float) return Widget_Style is
     (From ((Width => Set (Size (Px (W))), Height => Set (Size (Px (H))),
             others => <>)).Build);

   function Scene_Window return Adi.Window.Window_Handle is
      Win    : constant Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Device", (200.0, 240.0));
      Root   : constant Adi.Widget.Box.Box_Handle :=
        Adi.Widget.Box.Create_Handle;
      Doc    : constant Html.Html_View_Handle := Html.Create_Handle;
      View   : constant Views.Texture_View_Handle := Views.Create_Handle;
      Pixels : constant array (1 .. 8 * 8) of Interfaces.Unsigned_32 :=
        [others => 16#FF20_80C0#];
   begin
      Html.Set_On_Load_Asset_Result (Doc, Load_Asset'Unrestricted_Access);
      Html.Set_HTML (Doc, Page);
      Set_Part_Style (Html."+" (Doc), Main_Part, Sized (200.0, 200.0));
      Views.Set_Pixels (View, Pixels'Address, 8, 8, Pitch => 32);
      Set_Part_Style (Views."+" (View), Main_Part, Sized (30.0, 30.0));
      Add_Child (Adi.Widget.Box."+" (Root), Html."+" (Doc));
      Add_Child (Adi.Widget.Box."+" (Root), Views."+" (View));
      Adi.Window.Set_Root (Win, Adi.Widget.Box."+" (Root));
      return Win;
   end Scene_Window;

   --  FNV-1a over the frame a window is about to present
   Frame_Hash : Interfaces.Unsigned_32 := 0;

   procedure Hash_Frame
     (Win : Adi.Window.Window_Handle; Renderer : SDL_Renderer_Ptr)
   is
      pragma Unreferenced (Win);
      Shot : constant SDL_Surface_Ptr := SDL_RenderReadPixels (Renderer, null);
   begin
      Frame_Hash := 16#811C_9DC5#;
      if Shot /= null then
         declare
            Bytes : constant array (1 .. Integer (Shot.pitch * Shot.h))
              of Interfaces.Unsigned_8
              with Import, Address => Shot.pixels;
         begin
            for B of Bytes loop
               Frame_Hash :=
                 (Frame_Hash xor Interfaces.Unsigned_32 (B)) * 16#0100_0193#;
            end loop;
         end;
         SDL_DestroySurface (Shot);
      end if;
   end Hash_Frame;

   function SDL_Window_Of
     (Win : Adi.Window.Window_Handle) return Adi.SDL.Video.SDL_Window_Ptr
   is
      Ref : constant Adi.Window.Window_Ref := Adi.Window.Borrow (Win);
   begin
      return Adi.Window.Get_SDL_Window (Ref.Ptr.all);
   end SDL_Window_Of;

   procedure Push
     (Win : Adi.Window.Window_Handle; Kind : Adi.SDL.Events.SDL_EventType)
   is
      function SDL_GetWindowID
        (Window : Adi.SDL.Video.SDL_Window_Ptr) return Uint32
        with Import, Convention => C, External_Name => "SDL_GetWindowID";
      Event : aliased Adi.SDL.Events.SDL_Event :=
        (Event_Type => Kind, others => <>);
      --  SDL_RenderEvent.windowID follows the type, 4 bytes reserved and
      --  the timestamp.
      Id : Uint32 with Import, Address => Event.Storage (13)'Address;
   begin
      Id := SDL_GetWindowID (SDL_Window_Of (Win));
      Assert (Boolean (Adi.SDL.Events.SDL_PushEvent (Event'Access)),
              "the event should be pushed");
   end Push;

   --  As the frame loop does; returns the hash of what was drawn, 0 when
   --  nothing was.
   function Step
     (Win : Adi.Window.Window_Handle) return Interfaces.Unsigned_32 is
   begin
      Frame_Hash := 0;
      Adi.Window.Pump_Window_Store;
      Adi.Window.Render (Win);
      return Frame_Hash;
   end Step;

   function Stats
     (Win : Adi.Window.Window_Handle) return Adi.Window.Texture_Stats
     renames Adi.Window.Get_Texture_Stats;

   procedure Test_Device_Reset is
      use Adi.SDL.Events;
      use type Uint32;
      A : Adi.Window.Window_Handle := Scene_Window;
      B : Adi.Window.Window_Handle := Scene_Window;
      Drawn  : Interfaces.Unsigned_32;
      Id     : Uint32;

      --  Never reused, as a renderer's address may be
      function Renderer_Id return Uint32 is
         function SDL_GetRendererProperties
           (Renderer : SDL_Renderer_Ptr) return Uint32
           with Import, Convention => C,
                External_Name => "SDL_GetRendererProperties";
      begin
         return SDL_GetRendererProperties (Adi.Window.Get_Renderer (A));
      end Renderer_Id;

      Told : Natural := 0;

      procedure On_Reset (Win : Adi.Window.Window_Handle) is
         pragma Unreferenced (Win);
      begin
         Told := Told + 1;
      end On_Reset;

      procedure Reset_In_Frame (Win : Adi.Window.Window_Handle) is
      begin
         Push (Win, SDL_EVENT_RENDER_DEVICE_RESET);
         Adi.Window.Pump_Window_Store;
         Assert (Renderer_Id = Id and then Told = 0,
                 "nothing is rebuilt or told under a callback");
      end Reset_In_Frame;
   begin
      Section ("a device reset or lost rebuilds the window it happened in");

      Adi.Window.Set_Texture_Budget (A, 8 * MB);
      Adi.Window.Connect_Post_Render (A, Hash_Frame'Unrestricted_Access);
      Adi.Window.Connect_Post_Render (B, Hash_Frame'Unrestricted_Access);
      Drawn := Step (A);
      Assert (Step (B) = Drawn, "two windows of one scene draw the same");
      for K in Adi.Texture_Cache.Texture_Kind loop
         Assert (Stats (A).By_Kind (K).Count > 0,
                 "the scene should draw a " & K'Image);
      end loop;

      for Kind in SDL_EVENT_RENDER_DEVICE_RESET
                    .. SDL_EVENT_RENDER_DEVICE_LOST
      loop
         Id := Renderer_Id;
         Push (A, Kind);
         Push (A, SDL_EVENT_RENDER_TARGETS_RESET);
         Assert (Step (A) = Drawn, Kind'Image & " should be drawn over");
         Assert (Renderer_Id /= Id, "on a new renderer");
         Assert (Stats (A).Budget = 8 * MB and then Stats (A).Frames = 1,
                 "with a new cache of the same budget");
      end loop;
      Assert (Step (A) = 0 and then Step (B) = 0,
              "and nothing more, nor the other window");

      Push (A, SDL_EVENT_RENDER_TARGETS_RESET);
      Assert (Step (A) = Drawn and then Stats (A).Frames = 2,
              "reset targets are drawn again with the textures there are");

      Id := Renderer_Id;
      Adi.Window.Connect_Device_Reset (A, On_Reset'Unrestricted_Access);
      declare
         Frame : constant Adi.Window.Frame_Signals.Connection_Id :=
           Adi.Window.Connect_Frame (A, Reset_In_Frame'Unrestricted_Access);
      begin
         Adi.Window.Request_Redraw (A);
         Adi.Window.Render (A);
         Adi.Window.Disconnect_Frame (A, Frame);
      end;
      Assert (Step (A) = Drawn and then Renderer_Id /= Id and then Told = 1,
              "but once it is over");

      Adi.Window.Destroy (A);
      Adi.Window.Destroy (B);
   end Test_Device_Reset;

   procedure Test_No_Renderer is
      use Adi.SDL.Events;
      use Interfaces.C.Strings;
      A : Adi.Window.Window_Handle := Scene_Window;
      B : Adi.Window.Window_Handle := Scene_Window;
      Drawn : Interfaces.Unsigned_32;
      Taken : SDL_Renderer_Ptr;
      Hint  : chars_ptr := New_String (SDL_HINT_RENDER_DRIVER);
      None  : chars_ptr := New_String ("none");

      --  SDL_HINT_OVERRIDE: an environment variable outranks SDL_SetHint
      function SDL_SetHintWithPriority
        (Name, Value : chars_ptr; Priority : Interfaces.C.int) return C_bool
        with Import, Convention => C,
             External_Name => "SDL_SetHintWithPriority";
      function SDL_ResetHint (Name : chars_ptr) return C_bool
        with Import, Convention => C, External_Name => "SDL_ResetHint";

      function Pump_Raises return Boolean is
      begin
         Adi.Window.Pump_Window_Store;
         return False;
      exception
         when SDL_Error => return True;
      end Pump_Raises;
   begin
      Section ("SDL_Error while there is no renderer for a lost device");

      Adi.Window.Connect_Post_Render (A, Hash_Frame'Unrestricted_Access);
      Adi.Window.Connect_Post_Render (B, Hash_Frame'Unrestricted_Access);
      Drawn := Step (A);
      Assert (Step (B) = Drawn, "two windows of one scene draw the same");

      Assert (Boolean (SDL_SetHintWithPriority (Hint, None, 2)),
              "no renderer should be to be had");
      Push (A, SDL_EVENT_RENDER_DEVICE_LOST);
      Assert (Pump_Raises, "the pump should raise");
      Push (A, SDL_EVENT_RENDER_DEVICE_RESET);
      Assert (Pump_Raises, "and again, whatever is reported meanwhile");
      Assert (Boolean (SDL_ResetHint (Hint)), "the hint should be reset");

      --  SDL makes no second renderer for a window
      Taken := SDL_CreateRenderer (SDL_Window_Of (A), Null_Ptr);
      Push (B, SDL_EVENT_RENDER_DEVICE_RESET);
      Assert (Pump_Raises, "one window still has none");
      Frame_Hash := 0;
      Adi.Window.Render (B);
      Assert (Frame_Hash = Drawn and then Stats (B).Frames = 1,
              "the window after it should be recovered all the same");
      SDL_DestroyRenderer (Taken);
      Assert (Step (A) = Drawn, "and the first once there is one");

      Free (Hint);
      Free (None);
      Adi.Window.Destroy (A);
      Adi.Window.Destroy (B);
   end Test_No_Renderer;

   --  An application's own texture goes with the device, and wrapping its
   --  handle again would have SDL read through it.
   procedure Test_Foreign_Texture_Is_Dropped is
      use Adi.SDL.Events;
      Win  : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Foreign", (40.0, 40.0));
      View : constant Views.Texture_View_Handle := Views.Create_Handle;

      procedure Give is
      begin
         Views.Set_Texture (View, Views.OpenGL, 7, 8, 8);
      end Give;

      function Reported return Boolean is
         Unused : constant Interfaces.Unsigned_32 := Step (Win);
      begin
         return Ada.Strings.Fixed.Index
                  (Views.Last_Error (View), "device was reset") > 0;
      end Reported;
   begin
      Section ("an application's texture is asked for again");

      Adi.Window.Set_Root (Win, Views."+" (View));
      Give;
      Assert (not Reported, "nothing was reset yet");
      Push (Win, SDL_EVENT_RENDER_DEVICE_RESET);
      Assert (Reported, "the reset is the reason, whatever failed before");
      Give;
      Assert (not Reported, "a texture given again should be tried");
      Push (Win, SDL_EVENT_RENDER_DEVICE_LOST);
      Give;
      Assert (Reported, "one given before the recovery is gone too");

      Adi.Window.Destroy (Win);
   end Test_Foreign_Texture_Is_Dropped;

   procedure Test_Device_Reset_Signal is
      use Adi.SDL.Events;
      use type Adi.Window.Window_Handle;
      package Dialogs renames Adi.Widget.Dialog;
      type Deed is (Nothing, Make, Open, Swap, Fail, Replace);

      A : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Signal A", (80.0, 80.0));
      B : Adi.Window.Window_Handle :=
        Adi.Window.Create_Window_Handle ("Signal B", (80.0, 80.0));
      Made   : Adi.Window.Window_Handle;
      View   : constant Views.Texture_View_Handle := Views.Create_Handle;
      Box    : constant Dialogs.Dialog_Handle := Dialogs.Create_Handle;
      Id     : Adi.Window.Device_Reset_Signals.Connection_Id;
      Next   : Deed := Nothing;
      Heard  : Adi.Window.Window_Handle;
      Calls, Later : Natural := 0;
      Handler_Error : exception;

      procedure Count_Later (Win : Adi.Window.Window_Handle) is
         pragma Unreferenced (Win);
      begin
         Later := Later + 1;
      end Count_Later;

      procedure On_Reset (Win : Adi.Window.Window_Handle) is
         Gone : Adi.Window.Window_Handle := Win;
         Tex  : SDL_Texture_Ptr;
      begin
         Calls := Calls + 1;
         Heard := Win;
         case Next is
            when Nothing => null;
            when Make =>
               Tex := SDL_CreateTexture
                 (Adi.Window.Get_Renderer (Win), SDL_PIXELFORMAT_RGBA32,
                  SDL_TEXTUREACCESS_STATIC, 8, 8);
               Assert (Tex /= null and then Stats (Win).Frames = 0,
                       "a texture can be made before the next frame");
               SDL_DestroyTexture (Tex);
               Views.Set_Texture (View, Views.OpenGL, 7, 8, 8);
            when Open => Dialogs.Show (Box);
            when Swap =>
               Adi.Window.Disconnect_Device_Reset (Win, Id);
               Adi.Window.Connect_Device_Reset
                 (Win, Count_Later'Unrestricted_Access);
            when Fail => raise Handler_Error;
            when Replace =>
               Next := Nothing;
               Made := Adi.Window.Create_Window_Handle ("Made", (80.0, 80.0));
               Adi.Window.Destroy (Gone);
         end case;
      end On_Reset;

      --  Two frames, for a handler called again
      procedure Check (Kind : SDL_EventType; Then_Do : Deed; Count : Natural) is
         Unused : Interfaces.Unsigned_32;
      begin
         Calls := 0;
         Next := Then_Do;
         Push (A, Kind);
         begin
            Unused := Step (A);
            Assert (Then_Do /= Fail, "a handler's exception leaves the pump");
         exception
            when Handler_Error => null;
         end;
         Unused := Step (A);
         Assert (Calls = Count and then Stats (A).Frames > 0,
                 Then_Do'Image & ": handler calls" & Calls'Image);
      end Check;
   begin
      Section ("an application hears of a device reset, once");
      Adi.Window.Set_Root (A, Views."+" (View));
      Dialogs.Attach_Window (Box, A);
      Id := Adi.Window.Connect_Device_Reset (A, On_Reset'Unrestricted_Access);
      Adi.Window.Connect_Device_Reset (B, On_Reset'Unrestricted_Access);

      Check (SDL_EVENT_RENDER_TARGETS_RESET, Nothing, 0);
      Check (SDL_EVENT_RENDER_DEVICE_LOST, Make, 1);
      Assert (Ada.Strings.Fixed.Index
                (Views.Last_Error (View), "device was reset") = 0,
              "the texture a handler gave should be tried");
      Check (SDL_EVENT_RENDER_DEVICE_RESET, Open, 1);
      Assert (Dialogs.Is_Shown (Box), "a handler may open a dialog");
      Push (B, SDL_EVENT_RENDER_DEVICE_RESET);
      Check (SDL_EVENT_RENDER_DEVICE_RESET, Fail, 2);
      Check (SDL_EVENT_RENDER_DEVICE_RESET, Swap, 1);
      Check (SDL_EVENT_RENDER_DEVICE_RESET, Nothing, 0);
      Assert (Later = 1, "a handler connected meanwhile hears the next");

      Adi.Window.Connect_Device_Reset (A, On_Reset'Unrestricted_Access);
      Next := Replace;
      Push (A, SDL_EVENT_RENDER_DEVICE_RESET);
      Push (B, SDL_EVENT_RENDER_DEVICE_RESET);
      Adi.Window.Pump_Window_Store;
      Assert (not Adi.Window.Is_Valid (A) and then Adi.Window.Is_Valid (Made)
              and then Calls = 2 and then Heard = B,
              "a handler may replace its window, and the next one hears");
      Adi.Window.Destroy (B);
      Adi.Window.Destroy (Made);
   end Test_Device_Reset_Signal;

begin
   if not Ada.Environment_Variables.Exists ("SDL_VIDEODRIVER") then
      Ada.Environment_Variables.Set ("SDL_VIDEODRIVER", "dummy");
   end if;

   Start_Suite ("Render textures test");

   Canvas := SDL_CreateSurface (8, 8, SDL_PIXELFORMAT_RGBA32);
   if Canvas = null then
      Assert (False, "SDL should provide a surface");
      Finish;
      return;
   end if;

   Renderer := SDL_CreateSoftwareRenderer (Canvas);
   if Renderer = null then
      Assert (False, "SDL should provide a software renderer");
      Finish;
      return;
   end if;

   Test_Context_Owns_A_Cache;
   Test_Destroy_Releases_Textures;
   Test_Advance_Frame_Threads_Through;

   Test_Raster_Scale_Mode_Is_Keyed;
   Test_SVG_Raster_Is_Capped;
   Test_Image_Destroyed_Between_Build_And_Draw;
   Test_Shadow_Is_Cached_And_Charged;
   Test_Huge_Radius_Is_Clamped;
   Test_Large_Radius_Is_Scaled;
   Test_Distinct_Shapes_Are_Distinct_Entries;
   Test_Budget_Retains_Idle_Shadows;
   Test_Shadow_Is_Outside_The_Box;
   Test_Failed_Call_Is_Logged;

   SDL_DestroyRenderer (Renderer);
   SDL_DestroySurface (Canvas);

   Test_Window_Budget_Is_Per_Window;
   Test_Only_Drawn_Frames_Age_The_Cache;

   Assert (Boolean (Adi.SDL.TTF.TTF_Init), "TTF_Init should succeed");
   Icon := Adi.Image.Load_SVG_From_String (Fixture_SVG);
   Photo := Adi.Image.Create_From_Surface
     (SDL_CreateSurface (12, 12, SDL_PIXELFORMAT_XRGB8888));
   Test_Device_Reset;
   Test_No_Renderer;
   Test_Foreign_Texture_Is_Dropped;
   Test_Device_Reset_Signal;

   Finish;
end Render_Textures_Test;
