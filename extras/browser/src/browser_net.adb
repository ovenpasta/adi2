--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers.Vectors;
with Ada.Exceptions;
with Ada.Real_Time;
with Ada.Strings.Fixed;
with Ada.Unchecked_Deallocation;

with AHT.Bytes;
with AHT.HTTP;
with AHT.HTTP.Client;
with AHT.HTTP.Connection_Pools;
with AHT.HTTP.Request;
with AHT.HTTP.Response;
with AHT.HTTP.Status;
with AHT.Transport;
with AHT.Transport.TLS;
with AHT.URL;

with Adi.Dispatch;

with Browser_URLs;

package body Browser_Net is

   Worker_Count  : constant := 4;

   --  Idle connections the workers share; each request vets one it is
   --  handed by the address it leads to.
   Connections : constant AHT.HTTP.Connection_Pools.Pool_Ref :=
     AHT.HTTP.Connection_Pools.Create
       (Max_Idle_Per_Host => Worker_Count, Max_Idle => Max_Idle_Connections,
        Idle_Timeout => Idle_Seconds);

   type Cancel_Access is access AHT.HTTP.Client.Cancel_Handle;
   procedure Free is new Ada.Unchecked_Deallocation
     (AHT.HTTP.Client.Cancel_Handle, Cancel_Access);

   type Job is record
      Id            : Positive := 1;
      Kind          : Request_Kind := Page;
      URL           : Unbounded_String;
      Generation    : Natural := 0;
      Allow_Private : Boolean := False;
      Max_Hops      : Natural := Max_Redirects;
   end record;

   package Job_Vectors is new Ada.Containers.Vectors (Positive, Job);

   type Running_Job is record
      Id         : Positive := 1;
      Kind       : Request_Kind := Page;
      Generation : Natural := 0;
      Handle     : Cancel_Access;
   end record;

   package Running_Vectors is new Ada.Containers.Vectors (Positive, Running_Job);

   package Result_Vectors is new Ada.Containers.Vectors (Positive, Result);

   protected Queue is
      --  The next job, pages first, or Done once stopping. Stylesheets
      --  and images take at most all workers but one.
      entry Get (J : out Job; Done : out Boolean);
      procedure Put (J : Job);
      procedure Cancel_Before (Generation : Natural);
      --  A job's cancel handle while it runs. Cancelling calls into the
      --  handle's own protected object, never blocking.
      procedure Running (J : Job; Handle : Cancel_Access);
      procedure Finished (J : Job);
      function Is_Current (Generation : Natural) return Boolean;
      function Next_Id return Positive;
      procedure Stop;
   private
      Jobs     : Job_Vectors.Vector;
      Active   : Running_Vectors.Vector;
      Oldest   : Natural := 0;
      Ids      : Positive := 1;
      Stopping : Boolean := False;
      --  Queued pages and other requests, and other requests being fetched.
      Pages, Subresources, Busy_Subresources : Natural := 0;
   end Queue;

   protected Results is
      procedure Put (R : Result);
      procedure Take (R : out Result; Found : out Boolean);
   private
      Waiting : Result_Vectors.Vector;
   end Results;

   protected body Queue is

      entry Get (J : out Job; Done : out Boolean)
        when Stopping or else Pages > 0
             or else (Subresources > 0 and then Busy_Subresources < Worker_Count - 1)
      is
      begin
         Done := Stopping;
         if Stopping then
            return;
         end if;
         for K in 1 .. Natural (Jobs.Length) loop
            if Jobs (K).Kind = Page or else Pages = 0 then
               J := Jobs (K);
               Jobs.Delete (K);
               if J.Kind = Page then
                  Pages := Pages - 1;
               else
                  Subresources := Subresources - 1;
                  Busy_Subresources := Busy_Subresources + 1;
               end if;
               return;
            end if;
         end loop;
      end Get;

      procedure Put (J : Job) is
      begin
         if not Stopping and then J.Generation >= Oldest then
            Jobs.Append (J);
            Ids := Ids + 1;
            if J.Kind = Page then
               Pages := Pages + 1;
            else
               Subresources := Subresources + 1;
            end if;
         end if;
      end Put;

      procedure Cancel_Before (Generation : Natural) is
         K : Positive := 1;
      begin
         Oldest := Natural'Max (Oldest, Generation);
         while K <= Natural (Jobs.Length) loop
            if Jobs (K).Generation < Oldest then
               if Jobs (K).Kind = Page then
                  Pages := Pages - 1;
               else
                  Subresources := Subresources - 1;
               end if;
               Jobs.Delete (K);
            else
               K := K + 1;
            end if;
         end loop;
         for R of Active loop
            if R.Generation < Oldest then
               AHT.HTTP.Client.Cancel (R.Handle.all);
            end if;
         end loop;
      end Cancel_Before;

      procedure Running (J : Job; Handle : Cancel_Access) is
      begin
         Active.Append
           (Running_Job'(Id => J.Id, Kind => J.Kind, Generation => J.Generation,
                         Handle => Handle));
         if J.Generation < Oldest or else Stopping then
            AHT.HTTP.Client.Cancel (Handle.all);
         end if;
      end Running;

      procedure Finished (J : Job) is
      begin
         for K in 1 .. Natural (Active.Length) loop
            if Active (K).Id = J.Id then
               Active.Delete (K);
               exit;
            end if;
         end loop;
         if J.Kind /= Page and then Busy_Subresources > 0 then
            Busy_Subresources := Busy_Subresources - 1;
         end if;
      end Finished;

      function Is_Current (Generation : Natural) return Boolean is
        (not Stopping and then Generation >= Oldest);

      function Next_Id return Positive is (Ids);

      procedure Stop is
      begin
         Stopping := True;
         Jobs.Clear;
         Pages := 0;
         Subresources := 0;
         for R of Active loop
            AHT.HTTP.Client.Cancel (R.Handle.all);
         end loop;
      end Stop;

   end Queue;

   protected body Results is

      procedure Put (R : Result) is
      begin
         Waiting.Append (R);
      end Put;

      procedure Take (R : out Result; Found : out Boolean) is
      begin
         Found := not Waiting.Is_Empty;
         if Found then
            R := Waiting.First_Element;
            Waiting.Delete_First;
         end if;
      end Take;

   end Results;

   --  The choice Set_Trust left: none at first.
   protected Trust_Store is
      procedure Set (Trust : Browser_Trust.Choice);
      function Get return Browser_Trust.Choice;
   private
      Current : Browser_Trust.Choice;
   end Trust_Store;

   protected body Trust_Store is

      procedure Set (Trust : Browser_Trust.Choice) is
      begin
         Current := Trust;
      end Set;

      function Get return Browser_Trust.Choice is (Current);

   end Trust_Store;

   Notify_Target : Notify_Proc := null;
   pragma Atomic (Notify_Target);

   Too_Large : exception;

   function Accept_Header (Kind : Request_Kind) return String is
     (case Kind is
         when Page       => "text/html, application/xhtml+xml, text/plain;q=0.8, */*;q=0.5",
         when Stylesheet => "text/css",
         when Image      => "image/png, image/jpeg, image/gif, image/svg+xml");

   function Names_Lookup (E : Ada.Exceptions.Exception_Occurrence) return Boolean is
     (Browser_URLs.Is_Name_Lookup_Failure (Ada.Exceptions.Exception_Message (E)));

   --  One request, redirects and all, into R. Nothing raises out of it.
   --  Unreached: its first host was not found or did not connect in time,
   --  so nothing was asked of it. Spent: seconds an earlier try took.
   procedure Fetch
     (J         : Job;
      Cancel    : in out AHT.HTTP.Client.Cancel_Handle;
      R         : out Result;
      Unreached : out Boolean;
      Spent     : Natural := 0)
   is
      Client    : AHT.HTTP.Client.Client_Type;
      Body_Text : Unbounded_String;
      --  What the last hop dialled: any address at all, and any public.
      Dialled, Dialled_Public : Boolean := False;
      --  A hop was public, by its name or where it was dialled: what
      --  follows it is kept off the local network, so a public site
      --  cannot send a request there by redirecting it.
      Public_Origin : Boolean := False;
      --  Whether a redirect was refused past J.Max_Hops.
      Too_Many : Boolean := False;
      --  The anchors for this fetch, redirects and all.
      Trust : constant Browser_Trust.Choice := Trust_Store.Get;

      function May_Reach_Local return Boolean is (J.Allow_Private and then not Public_Origin);

      procedure Sink (Chunk : AHT.Bytes.Byte_Array)
        with Local_Restrictions => (No_Secondary_Stack)
      is
      begin
         if Length (Body_Text) + Chunk'Length > Limit (J.Kind) then
            raise Too_Large;
         end if;
         for B of Chunk loop
            Append (Body_Text, Character'Val (Integer (B)));
         end loop;
      end Sink;

      --  Each hop stays on http and https, and off the local network
      --  unless the request may reach it.
      function On_Redirect
        (From, To : AHT.URL.URL_Type;
         Status   : AHT.HTTP.Status.Status_Code;
         Hop      : Positive) return AHT.HTTP.Client.Redirect_Decision
      is
         pragma Unreferenced (Status);
      begin
         if Hop > J.Max_Hops then
            Too_Many := True;
            return AHT.HTTP.Client.Refuse;
         elsif not Browser_URLs.Follows_Redirect
           (AHT.URL.To_String (From), AHT.URL.To_String (To),
            Dialled_Public => Dialled_Public,
            Allow_Private  => J.Allow_Private,
            Public_Origin  => Public_Origin)
         then
            return AHT.HTTP.Client.Refuse;
         end if;
         Dialled := False;
         Dialled_Public := False;
         --  Counted in R whether the fetch succeeds or not.
         R.Redirects := Hop;
         return AHT.HTTP.Client.Follow;
      end On_Redirect;

      --  Where a name really leads, pooled connections included.
      function On_Address (Host, Address : String) return Boolean is
         pragma Unreferenced (Host);
         Public : constant Boolean := Browser_URLs.Is_Public_Address (Address);
      begin
         Dialled := True;
         Dialled_Public := Dialled_Public or else Public;
         return Public or else May_Reach_Local;
      end On_Address;
   begin
      R := (Kind => J.Kind, Generation => J.Generation, URL => J.URL, others => <>);
      Unreached := False;
      if not Browser_URLs.Is_Web (To_String (J.URL)) then
         R.Error := To_Unbounded_String ("Only http and https addresses are fetched.");
         return;
      elsif not J.Allow_Private and then Browser_URLs.Is_Private (To_String (J.URL)) then
         R.Error := To_Unbounded_String
           ("A public page cannot reach an address on this machine or its network.");
         return;
      end if;

      Client.User_Agent := To_Unbounded_String ("AdiBrowser/0.1");
      Client.Timeout_Seconds := Integer'Max (1, Timeout - Spent);
      Client.Resolve_Timeout := AHT.HTTP.Client.Seconds (Reach_Timeout);
      Client.Connect_Timeout := AHT.HTTP.Client.Seconds (Reach_Timeout);
      Client.Handshake_Deadline := AHT.HTTP.Client.Seconds (Reach_Timeout);
      Client.Max_Redirects := Max_Redirects;
      --  One byte over the limit, so Sink is what finds a body too large.
      Client.Max_Decoded_Bytes := AHT.HTTP.Response.Decode_Limit (Limit (J.Kind) + 1);
      Client.Pool := Connections;
      --  Exactly the anchors chosen; never unverified, never the store
      --  re-read per connection.
      Client.Insecure := False;
      Client.Use_System_Roots := False;
      Client.CA_Path := Trust.CA_Path;
      Client.CA_PEM := Trust.CA_PEM;

      declare
         Req  : AHT.HTTP.Request.Request_Type;
         Resp : AHT.HTTP.Response.Response_Type;
      begin
         Req.Target := AHT.URL.Parse (To_String (J.URL));
         Req.Headers.Set ("accept", Accept_Header (J.Kind));
         AHT.HTTP.Client.Send_Streaming
           (Client, Req, Resp, Sink'Access, Cancel,
            On_Redirect => On_Redirect'Access,
            On_Address  => On_Address'Access);
         R.OK := True;
         R.Status := Natural (Resp.Status);
         R.Final_URL := To_Unbounded_String (AHT.URL.To_String (Resp.Final_URL));
         R.Local := Browser_URLs.Is_Local_Page
           (To_String (R.Final_URL), Dialled_Private => Dialled and then not Dialled_Public);
         R.Content_Type := To_Unbounded_String (Resp.Headers.Get ("content-type"));
         R.Data := Body_Text;
      end;
   exception
      when Too_Large =>
         R.Error := To_Unbounded_String
           ("Larger than" & Natural'Image (Limit (J.Kind) / 2**20) & " MiB.");
      when AHT.Transport.Aborted_Error =>
         R.Error := To_Unbounded_String ("Cancelled.");
      when E : AHT.Transport.Timeout_Error =>
         R.Name_Unknown := Names_Lookup (E);
         Unreached := R.Redirects = 0
           and then (R.Name_Unknown
                     or else Browser_URLs.Is_Connect_Timeout (Ada.Exceptions.Exception_Message (E)));
         R.Error := To_Unbounded_String
           (if R.Name_Unknown
            then "Looking up the site's name took too long. Check the connection, then reload."
            else "The site did not answer in time. Reload to try again.");
      when E : AHT.Transport.TLS.TLS_Error =>
         R.Error := To_Unbounded_String ("The secure connection failed: ");
         Append (R.Error, Ada.Exceptions.Exception_Message (E));
         --  Why there are no anchors, when that is the failure.
         if Length (Trust.CA_Path) = 0 and then Length (Trust.CA_PEM) = 0
           and then Length (Trust.Description) > 0
         then
            Append (R.Error, ". ");
            Append (R.Error, Trust.Description);
         end if;
      when E : AHT.Transport.Transport_Error =>
         R.Name_Unknown := Names_Lookup (E);
         Unreached := R.Name_Unknown and then R.Redirects = 0;
         R.Error := To_Unbounded_String
           ((if Dialled and then not May_Reach_Local and then not Dialled_Public
             then "A public page cannot reach an address on this machine or its network."
             elsif R.Name_Unknown
             then "The site's name could not be found. Check the address and the connection."
             elsif Ada.Strings.Fixed.Index
                     (Ada.Exceptions.Exception_Message (E), "Connection refused") > 0
             then "The site refused the connection. Check the address, or reload later."
             else "Could not connect: " & Ada.Exceptions.Exception_Message (E)));
      when E : AHT.HTTP.Redirect_Error =>
         R.Error := To_Unbounded_String
           (if Too_Many
            then "More than" & Natural'Image (J.Max_Hops) & " redirects."
            else "Refused a redirect: " & Ada.Exceptions.Exception_Message (E));
      when E : AHT.URL.Parse_Error =>
         R.Error := To_Unbounded_String
           ("Not a valid address: " & Ada.Exceptions.Exception_Message (E));
      when E : AHT.HTTP.HTTP_Error | AHT.HTTP.Protocol_Error =>
         R.Error := To_Unbounded_String
           ("The server's response could not be read: " & Ada.Exceptions.Exception_Message (E));
      when E : others =>
         R.Error := To_Unbounded_String (Ada.Exceptions.Exception_Message (E));
   end Fetch;

   task type Worker with Storage_Size => Worker_Stack_Size;

   task body Worker is
      use type Ada.Real_Time.Time;

      J    : Job;
      Done : Boolean;
   begin
      loop
         Queue.Get (J, Done);
         exit when Done;
         declare
            Handle    : Cancel_Access;
            Started   : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
            Unreached : Boolean;
            R         : Result :=
              (Kind => J.Kind, Generation => J.Generation, URL => J.URL, others => <>);
         begin
            --  Whatever goes wrong, the worker goes on and a result says
            --  so: a worker that died would leave the pool short, and a
            --  result never delivered would leave the page waiting.
            begin
               Handle := new AHT.HTTP.Client.Cancel_Handle;
               Queue.Running (J, Handle);
               Fetch (J, Handle.all, R, Unreached);
               --  Cancelled since, Handle stops this one before it dials.
               if Unreached then
                  Fetch
                    (J, Handle.all, R, Unreached,
                     Spent => Natural (Ada.Real_Time.To_Duration
                                         (Ada.Real_Time.Clock - Started)));
               end if;
            exception
               when others =>
                  R.OK := False;
                  R.Data := Null_Unbounded_String;
                  R.Error := To_Unbounded_String ("The request failed.");
            end;
            Queue.Finished (J);
            Free (Handle);
            if Queue.Is_Current (J.Generation) and then Notify_Target /= null then
               Results.Put (R);
               Adi.Dispatch.Post (Adi.Dispatch.Deferred_Proc (Notify_Target));
            end if;
         exception
            when others =>
               null;
         end;
      end loop;
   end Worker;

   Pool : array (1 .. Worker_Count) of Worker;
   pragma Unreferenced (Pool);

   procedure Start (Notify : Notify_Proc) is
   begin
      Notify_Target := Notify;
   end Start;

   procedure Set_Trust (Trust : Browser_Trust.Choice) is
   begin
      Trust_Store.Set (Trust);
      --  No idle connection verified under other anchors is reused.
      AHT.HTTP.Connection_Pools.Clear (Connections);
   end Set_Trust;

   procedure Request
     (Kind          : Request_Kind;
      URL           : String;
      Generation    : Natural;
      Allow_Private : Boolean;
      Max_Hops      : Natural := Max_Redirects) is
   begin
      Queue.Put
        (Job'(Id            => Queue.Next_Id,
              Kind          => Kind,
              URL           => To_Unbounded_String (URL),
              Generation    => Generation,
              Allow_Private => Allow_Private,
              Max_Hops      => Max_Hops));
   end Request;

   procedure Cancel_Before (Generation : Natural) is
   begin
      Queue.Cancel_Before (Generation);
   end Cancel_Before;

   function Take (R : out Result) return Boolean is
      Found : Boolean;
   begin
      Results.Take (R, Found);
      return Found;
   end Take;

   procedure Stop is
   begin
      Queue.Stop;
      AHT.HTTP.Connection_Pools.Clear (Connections);
   end Stop;

end Browser_Net;
