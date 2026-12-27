--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

--  What the SVG units use of the library's, by its contract alone: its body
--  reaches the CSS units GNATprove 16.2 fails on.
private package Adi.UTF8 with SPARK_Mode is

   function Encode (Code : Natural) return String
   with Import, Global => null, Pre => Code <= 16#10FFFF#;

end Adi.UTF8;
