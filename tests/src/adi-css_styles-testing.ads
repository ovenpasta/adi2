--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Ada.Containers;

--  Instrumentation the tests need and applications do not.
package Adi.CSS_Styles.Testing is

   --  Called on every intern that reaches a style store, in a
   --  development build, once the store has answered: the store's key
   --  in perf_stats' style_stores (Store_Statistics.Store_Key for a
   --  value store, else "text", "gradients", "dash_arrays" or "calc"),
   --  the value's digest, and the index answered, zero for a refusal; a
   --  calc() expression's index is its root node. A value held in the
   --  reference, or a calc() folded to a length, reaches no store and
   --  is not reported; neither is a lookup that interns nothing
   --  (Line_Fits). Two builds interning the same values in the same
   --  order report the same sequence.
   type Intern_Trace is access procedure
     (Store : String; Digest : Ada.Containers.Hash_Type; Index : Natural);

   --  Null stops the trace.
   procedure Set_Intern_Trace (Trace : Intern_Trace);

end Adi.CSS_Styles.Testing;
