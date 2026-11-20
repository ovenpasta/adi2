--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with AHT.Root_Store;

with Adi.Settings;

--  The trust anchors https fetches verify certificates against, from
--  the first of these that applies:
--    1. Override: tls.ca_path in the settings file, an absolute path
--       to a PEM file or a directory of certificates, passed to AHT as
--       CA_Path. On OpenSSL a directory needs c_rehash names.
--    2. The system store, AHT.Root_Store.Load, when it yields a
--       certificate and was read whole: its PEM as CA_PEM.
--       SSL_CERT_FILE and SSL_CERT_DIR, when either is set, are that
--       store, so nothing else is tried when they yield none.
--    3. Bundled: Mozilla's roots as curl extracts them
--       (vendor/mozilla-ca/cacert.pem, embedded), as CA_PEM.
--  Only one source is used, never two merged. A settings file that
--  does not read, an override of the wrong kind or not absolute, or
--  SSL_CERT_FILE / SSL_CERT_DIR yielding nothing usable, is Refused:
--  no anchors at all, so every https fetch fails, rather than a wider
--  trust than was asked for.
package Browser_Trust is

   type Source_Kind is (Override, System_Store, Bundled, Refused);

   type Choice is record
      Source      : Source_Kind := Refused;
      --  CA_Path for Override, CA_PEM for System_Store and Bundled,
      --  neither for Refused; an empty CA_PEM (no certificate in the
      --  bundle) fails every https fetch as well.
      CA_Path     : Unbounded_String;
      CA_PEM      : Unbounded_String;
      --  For the reader: "Trust: ..." and, when an earlier source was
      --  passed over, refused or missing, why.
      Description : Unbounded_String;
      --  Description is worth a warning: Refused, Bundled, or an
      --  override that does not exist.
      Warning     : Boolean := False;
   end record;

   --  The override in a settings file at File, as the JSON backend
   --  loaded it into Root (Null_Value when missing or unreadable), and
   --  Exists whether the file does. Override is its tls.ca_path, ""
   --  for none; Problem why the file or the value cannot be used, ""
   --  when they can.
   procedure Read_Override
     (Root     : Adi.Settings.Setting_Value;
      Exists   : Boolean;
      File     : String;
      Override : out Unbounded_String;
      Problem  : out Unbounded_String);

   --  The choice for Problem (from Read_Override, refusing when not
   --  ""), an override path ("" for none) that does or does not exist,
   --  whether SSL_CERT_FILE or SSL_CERT_DIR is set and not empty, the
   --  system store as Load read it, and Bundle, the text of curl's
   --  cacert.pem. Store is not looked at under an override or a
   --  problem.
   function Decide
     (Problem        : String;
      Override       : String;
      Override_Found : Boolean;
      Env_Set        : Boolean;
      Store          : AHT.Root_Store.Roots;
      Bundle         : String) return Choice;

   --  Decide with the environment, the filesystem and the embedded
   --  bundle; the system store is read only when it is to be used.
   function Choose (Override : String; Problem : String := "") return Choice;

   --  The embedded cacert.pem, byte for byte.
   function Bundled_Text return String;

   --  The "CERTIFICATE" PEM blocks of Text, each line as it was, LF
   --  after each; text around and between them (curl's names and
   --  comments) and other blocks are left out. Count is how many.
   procedure Certificates
     (Text : String; PEM : out Unbounded_String; Count : out Natural);

   --  The date in curl's "## Certificate data from Mozilla as of: "
   --  line, runs of spaces made one; "" without one.
   function Bundle_Date (Text : String) return String;

end Browser_Trust;
