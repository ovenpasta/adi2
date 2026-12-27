--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0 OR MIT

--  Adi's copy of the unit wuffada has one of for each word size: this one
--  asks the compiler.
package Wuffs.Runtime.Target with Preelaborate, SPARK_Mode => Off is

   function CPU_Arch_Is_32_Bit return Boolean is (Standard'Address_Size = 32);

end Wuffs.Runtime.Target;
