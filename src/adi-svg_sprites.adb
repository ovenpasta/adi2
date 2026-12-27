--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with Adi.Log;

package body Adi.SVG_Sprites is

   use Adi.SVG_DOM;

   procedure Free is new Ada.Unchecked_Deallocation (Document, Document_Access);

   --  No_Node when Id names no symbol.
   function Lookup (Sheet : Sprite_Sheet; Id : String) return Node is
      N : constant Node :=
        (if Sheet.Tree = null then No_Node else Find (Sheet.Tree.all, Id));
   begin
      return (if N /= No_Node and then Kind (Sheet.Tree.all, N) = Symbol
              then N else No_Node);
   end Lookup;

   ---------------------------------------------------------------------------
   --  File reading (same pattern as Adi.CSS_Source)
   ---------------------------------------------------------------------------

   function Read_File (Path : String) return String is
      use Ada.Directories;
      File_Size : constant Natural := Natural (Size (Path));
   begin
      if File_Size = 0 then
         return "";
      end if;
      declare
         subtype Content_String is String (1 .. File_Size);
         F : Ada.Streams.Stream_IO.File_Type;
         S : Ada.Streams.Stream_IO.Stream_Access;
         Result : Content_String;
      begin
         Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
         S := Ada.Streams.Stream_IO.Stream (F);
         Content_String'Read (S, Result);
         Ada.Streams.Stream_IO.Close (F);
         return Result;
      end;
   end Read_File;

   ---------------------------------------------------------------------------
   --  Public API
   ---------------------------------------------------------------------------

   function Load (Path : String) return Sprite_Sheet_Access is
   begin
      if not Ada.Directories.Exists (Path) then
         Adi.Log.Error ("SVG sprite file not found: " & Path);
         return null;
      end if;

      return Sheet : constant Sprite_Sheet_Access :=
        Load_From_String (Read_File (Path))
      do
         if Sheet = null then
            Adi.Log.Error ("SVG sprite file does not load: " & Path);
         end if;
      end return;
   end Load;

   function Load_From_String (Source : String) return Sprite_Sheet_Access is
      Tree  : Document_Access := new Document;
      Count : Natural := 0;
      Loaded : Boolean;

      --  The symbols in the tree, wherever they are.
      procedure Count_Symbols is
         N : Node := Root (Tree.all);
      begin
         while N /= No_Node loop
            if Kind (Tree.all, N) = Symbol and then Has_Attribute (Tree.all, N, "id") then
               Count := Count + 1;
            end if;
            N := Following (Tree.all, N, Root (Tree.all));
         end loop;
      end Count_Symbols;
   begin
      Load (Tree.all, Source, Loaded);
      if not Loaded then
         Free (Tree.all);
         Free (Tree);
         return null;
      end if;

      Prepare (Tree.all);
      Count_Symbols;
      if Count = 0 then
         Adi.Log.Warning ("No <symbol> elements found in SVG sprite source");
      end if;
      return new Sprite_Sheet'(Tree => Tree, Count => Count);
   end Load_From_String;

   function Has_Symbol
     (Sheet : Sprite_Sheet;
      Id    : String) return Boolean is (Lookup (Sheet, Id) /= No_Node);

   function Symbol_Count (Sheet : Sprite_Sheet) return Natural is (Sheet.Count);

   function Get_Image
     (Sheet    : Sprite_Sheet;
      Id       : String;
      Tintable : Boolean := False) return Image_Owner
   is
      N      : constant Node := Lookup (Sheet, Id);
      Source : Unbounded_String;
   begin
      if N = No_Node then
         return Null_Image_Owner;
      end if;

      Append (Source, "<svg xmlns=""http://www.w3.org/2000/svg""");
      if Tintable then
         Append (Source, " fill=""#ffffff""");
      end if;
      --  Without a size of its own, an svg has its viewBox's.
      if Has_Attribute (Sheet.Tree.all, N, "viewBox") then
         Append (Source,
                 " viewBox=""" & Attribute (Sheet.Tree.all, N, "viewBox") & """>");
      else
         Append (Source, " width=""512"" height=""512"">");
      end if;
      Append (Source, To_Source (Sheet.Tree.all, N, Children_Only => True));
      Append (Source, "</svg>");

      return Adi.Image.Load_SVG_From_String
        (Source   => To_String (Source),
         Tintable => Tintable);
   end Get_Image;

   procedure Destroy (Sheet : in out Sprite_Sheet) is
   begin
      if Sheet.Tree /= null then
         Free (Sheet.Tree.all);
         Free (Sheet.Tree);
      end if;
      Sheet.Count := 0;
   end Destroy;

end Adi.SVG_Sprites;
