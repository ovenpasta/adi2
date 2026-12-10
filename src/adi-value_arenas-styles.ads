--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  A limited view: Adi.CSS_Styles' body, elaborated with its spec
--  (Elaborate_Body), names this package.
limited with Adi.CSS_Styles;

--  The arena a resolved style names a value of, Global_Values for none.
--  Adi.CSS_Styles, the one package that reads the ids a style holds,
--  answers it and sets Style_Arena at its elaboration, in development
--  builds; Adi.Resolved_Styles asks it there, once it is set, so that its
--  store, which outlives every arena, never takes a style naming one.
package Adi.Value_Arenas.Styles is

   type Style_Arena_Function is
     access function (S : Adi.CSS_Styles.Resolved_Style) return Value_Arena;

   Style_Arena : Style_Arena_Function;

end Adi.Value_Arenas.Styles;
