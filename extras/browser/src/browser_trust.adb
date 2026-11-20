--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;

with GNAT.OS_Lib;

with Adi.Assets;

with Browser_CA_Bundle;

package body Browser_Trust is

   use type AHT.Root_Store.Origin_Kind;

   Bundle_Key   : constant String := "mozilla-ca/cacert.pem";
   Begin_Marker : constant String := "-----BEGIN CERTIFICATE-----";
   End_Marker   : constant String := "-----END CERTIFICATE-----";
   Date_Marker  : constant String := "## Certificate data from Mozilla as of: ";

   procedure Certificates
     (Text : String; PEM : out Unbounded_String; Count : out Natural)
   is
      use Ada.Strings.Fixed;
      From : Natural := Text'First;
   begin
      PEM := Null_Unbounded_String;
      Count := 0;
      while From <= Text'Last loop
         declare
            B : constant Natural := Index (Text, Begin_Marker, From);
            E : constant Natural := (if B = 0 then 0 else Index (Text, End_Marker, B));
            --  A BEGIN of any label before E leaves this block open.
            Next : constant Natural :=
              (if E = 0 then 0 else Index (Text (B + 1 .. E), "-----BEGIN "));
         begin
            exit when E = 0;
            if Next = 0
              and then (B = Text'First or else Text (B - 1) = ASCII.LF)
            then
               Append (PEM, Text (B .. E + End_Marker'Length - 1));
               Append (PEM, ASCII.LF);
               Count := Count + 1;
               From := E + End_Marker'Length;
            else
               From := (if Next = 0 then E + End_Marker'Length else Next);
            end if;
         end;
      end loop;
   end Certificates;

   function Bundle_Date (Text : String) return String is
      use Ada.Strings.Fixed;
      At_Date : constant Natural := Index (Text, Date_Marker);
      Result  : Unbounded_String;
   begin
      if At_Date = 0 then
         return "";
      end if;
      for C of Text (At_Date + Date_Marker'Length .. Text'Last) loop
         exit when C in ASCII.LF | ASCII.CR;
         if C /= ' '
           or else (Length (Result) > 0 and then Element (Result, Length (Result)) /= ' ')
         then
            Append (Result, C);
         end if;
      end loop;
      return Trim (To_String (Result), Ada.Strings.Right);
   end Bundle_Date;

   function Image (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Left));

   procedure Read_Override
     (Root     : Adi.Settings.Setting_Value;
      Exists   : Boolean;
      File     : String;
      Override : out Unbounded_String;
      Problem  : out Unbounded_String)
   is
      use Adi.Settings;
   begin
      Override := Null_Unbounded_String;
      Problem := Null_Unbounded_String;
      if not Exists then
         return;
      elsif Kind (Root) /= Map_Kind then
         Append (Problem, "the settings file ");
         Append (Problem, File);
         Append (Problem, " does not read as a JSON object");
      elsif Contains (Root, "tls") then
         declare
            TLS : constant Setting_Value := Get (Root, "tls");
         begin
            if Kind (TLS) /= Map_Kind then
               Append (Problem, "tls in ");
               Append (Problem, File);
               Append (Problem, " is not an object");
            elsif Contains (TLS, "ca_path") then
               if Kind (Get (TLS, "ca_path")) /= String_Kind then
                  Append (Problem, "tls.ca_path in ");
                  Append (Problem, File);
                  Append (Problem, " is not a string");
               else
                  Override := To_Unbounded_String (As_String (Get (TLS, "ca_path")));
               end if;
            end if;
         end;
      end if;
   end Read_Override;

   function Decide
     (Problem        : String;
      Override       : String;
      Override_Found : Boolean;
      Env_Set        : Boolean;
      Store          : AHT.Root_Store.Roots;
      Bundle         : String) return Choice
   is
      R : Choice;
      D : Unbounded_String renames R.Description;
      Count : Natural;

      procedure Refuse (Why : String) is
      begin
         R.Source := Refused;
         R.Warning := True;
         Append (D, "none, so no secure page opens - ");
         Append (D, Why);
      end Refuse;
   begin
      Append (D, "Trust: ");
      if Problem /= "" then
         Refuse (Problem);
      elsif Override /= "" and then not GNAT.OS_Lib.Is_Absolute_Path (Override) then
         Refuse ("tls.ca_path is not an absolute path: ");
         Append (D, Override);
      elsif Override /= "" then
         R.Source := Browser_Trust.Override;
         R.CA_Path := To_Unbounded_String (Override);
         R.Warning := not Override_Found;
         Append (D, Override);
         if not Override_Found then
            Append (D, " - it does not exist, so no secure page opens");
         end if;
      elsif Store.Count > 0 and then not Store.Truncated then
         R.Source := System_Store;
         R.CA_PEM := Store.PEM;
         Append (D, (if Store.Origin = AHT.Root_Store.Environment
                     then "SSL_CERT_FILE / SSL_CERT_DIR, " else "system store, "));
         Append (D, Image (Store.Count));
         Append (D, " roots from ");
         Append (D, Store.Location);
      elsif Env_Set then
         Refuse ((if Store.Truncated
                  then "SSL_CERT_FILE / SSL_CERT_DIR set, but cut short at a limit"
                  else "SSL_CERT_FILE / SSL_CERT_DIR set, but no certificates found"));
      else
         R.Source := Bundled;
         R.Warning := True;
         Certificates (Bundle, R.CA_PEM, Count);
         if Count = 0 then
            Append (D, "none, so no secure page opens");
         else
            Append (D, "bundled Mozilla roots of ");
            Append (D, Bundle_Date (Bundle));
            Append (D, ", ");
            Append (D, Image (Count));
            Append (D, " roots");
         end if;
         if Store.Truncated then
            Append (D, " - the system store");
            if Length (Store.Location) > 0 then
               Append (D, " (");
               Append (D, Store.Location);
               Append (D, ")");
            end if;
            Append (D, " was cut short at a limit");
         else
            Append (D, " - no system store was found");
         end if;
      end if;
      return R;
   end Decide;

   function Bundle_Data return Adi.Assets.Asset_Data is
      use type Adi.Assets.Asset_Data;
   begin
      if Adi.Assets.Bundle_Lookup (Bundle_Key) = Adi.Assets.Null_Asset then
         Browser_CA_Bundle.Register_All;
      end if;
      return Adi.Assets.Bundle_Lookup (Bundle_Key);
   end Bundle_Data;

   function Choose (Override : String; Problem : String := "") return Choice is
      Data : constant Adi.Assets.Asset_Data := Bundle_Data;
      Text : constant String (1 .. Natural (Data.Length))
        with Import, Address => Data.Addr;

      function Found return Boolean is
      begin
         return Ada.Directories.Exists (Override);
      exception
         when others =>
            return False;
      end Found;

      function Set (Name : String) return Boolean is
        (Ada.Environment_Variables.Exists (Name)
         and then Ada.Environment_Variables.Value (Name) /= "");

      Env_Set : constant Boolean := Set ("SSL_CERT_FILE") or else Set ("SSL_CERT_DIR");
   begin
      if Problem /= "" or else Override /= "" then
         return Decide (Problem, Override, Found, Env_Set, (others => <>), Text);
      else
         return Decide ("", "", False, Env_Set, AHT.Root_Store.Load, Text);
      end if;
   end Choose;

   function Bundled_Text return String is
      Data : constant Adi.Assets.Asset_Data := Bundle_Data;
      Text : constant String (1 .. Natural (Data.Length))
        with Import, Address => Data.Addr;
   begin
      return Text;
   end Bundled_Text;

end Browser_Trust;
