--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

with Browser_Trust;

--  Fetching off the main thread. Requests queue to a few worker tasks;
--  each result is posted to the main thread through Adi.Dispatch, which
--  runs Notify there. Every request carries the page generation it was
--  made for, and a newer navigation cancels the older ones.
--
--  Only http and https are fetched. TLS certificates are always
--  verified, against the one source of trust anchors Set_Trust names
--  (Browser_Trust: a path the reader chose, else the system store read
--  once, else the bundled Mozilla roots); before Set_Trust, every https
--  fetch fails. Redirects are followed to http or https only, never
--  from https to http, five at most, or fewer as Request asks. Bodies
--  may come gzip or deflate coded. A response larger than its kind
--  allows, decoded, is cut off as an error, and every request is
--  bounded in time. Connections are kept alive between requests. One
--  worker is always left free for pages.
package Browser_Net is

   type Request_Kind is (Page, Stylesheet, Image);

   ----------------------------------------------------------------------
   --  Limits. Listed in docs/limits.md.
   ----------------------------------------------------------------------

   --  The bytes each kind may bring, decoded: past it, the fetch fails
   --  as too large.
   Limit : constant array (Request_Kind) of Positive :=
     [Page => 8 * 2**20, Stylesheet => 2**20, Image => 4 * 2**20];
   --  Redirects one fetch follows: past it, the fetch fails.
   Max_Redirects : constant := 5;
   --  Seconds a response may take to read, and to reach the server
   --  (resolve, connect, handshake): past either, the fetch times out.
   --  One whose first host's name did not resolve, or that did not
   --  connect in time, is tried once more, the first try's time taken
   --  from the reading's.
   Timeout       : constant := 20;
   Reach_Timeout : constant Duration := 8.0;
   --  Idle connections kept, and seconds one is kept: past either, it
   --  is closed.
   Max_Idle_Connections : constant := 16;
   Idle_Seconds         : constant Duration := 30.0;
   --  Each worker task's stack. A fetch takes about 200 KiB, most of it
   --  the TLS handshake; inflating and parsing an 8 MiB body about 80
   --  KiB. Past it, the fetch fails. The secondary stack grows on the
   --  heap.
   Worker_Stack_Size : constant := 2**20;

   type Result is record
      Kind         : Request_Kind := Page;
      Generation   : Natural := 0;
      --  What was asked for, and where it came from after redirects.
      URL          : Unbounded_String;
      Final_URL    : Unbounded_String;
      --  Final_URL may reach this machine and its network, as
      --  Browser_URLs.Is_Local_Page reads its name and what it was
      --  dialled at.
      Local        : Boolean := False;
      --  Redirects followed, to Final_URL or to where the fetch failed.
      Redirects    : Natural := 0;
      OK           : Boolean := False;
      Status       : Natural := 0;
      Content_Type : Unbounded_String;
      --  The body, one Character per byte.
      Data         : Unbounded_String;
      --  Why there is no body, for the reader; and whether it is that a
      --  host name did not resolve, or not in time
      --  (Browser_URLs.Is_Name_Lookup_Failure).
      Error        : Unbounded_String;
      Name_Unknown : Boolean := False;
   end record;

   --  Runs on the main thread once a result is waiting. Library level.
   type Notify_Proc is access procedure;

   procedure Start (Notify : Notify_Proc);

   --  The trust anchors for every fetch from now on, pages, stylesheets
   --  and images alike. Any thread.
   procedure Set_Trust (Trust : Browser_Trust.Choice);

   --  Allow_Private lets the request, and its redirects, reach a host on
   --  this machine or its network, by name or by the address a name
   --  leads to: a page there may load from it, but a public page may
   --  not reach into it. Redirects that came through a public host may
   --  not reach it either way. Max_Hops redirects at most are followed:
   --  past them, the fetch fails.
   procedure Request
     (Kind          : Request_Kind;
      URL           : String;
      Generation    : Natural;
      Allow_Private : Boolean;
      Max_Hops      : Natural := Max_Redirects)
     with Pre => Max_Hops <= Max_Redirects;

   --  Cancels what is queued or running for generations before
   --  Generation; their results are not delivered.
   procedure Cancel_Before (Generation : Natural);

   --  The next waiting result, if any. Main thread.
   function Take (R : out Result) return Boolean;

   --  Cancels everything and lets the workers end.
   procedure Stop;

end Browser_Net;
