--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Interfaces.C;            use Interfaces.C;
with Interfaces.C.Strings;
with Interfaces.C.Extensions;
with System;
package Adi.SDL is

    subtype Uint8 is Unsigned_8;
    subtype Uint16 is Unsigned_16;
    subtype Uint32 is Unsigned_32;
    subtype Uint64 is Unsigned_64;
    subtype Sint16 is Signed_16;
    subtype Sint32 is Signed_32;
    subtype Sint64 is Signed_64;
    subtype C_bool is Interfaces.C.C_bool;

    type SDL_Rect is record
        x : aliased int;
        y : aliased int;
        w : aliased int;
        h : aliased int;
    end record with
       Convention => C_Pass_By_Copy;

    type SDL_FRect is record
        x : aliased Float;
        y : aliased Float;
        w : aliased Float;
        h : aliased Float;
    end record with
       Convention => C_Pass_By_Copy;

    type SDL_FPoint is record
        x : aliased Float;
        y : aliased Float;
    end record with
       Convention => C_Pass_By_Copy;

    type SDL_FColor is record
        r : aliased Float;
        g : aliased Float;
        b : aliased Float;
        a : aliased Float;
    end record with
       Convention => C_Pass_By_Copy;

    type SDL_InitFlags is new Interfaces.Unsigned_32;
    SDL_INIT_AUDIO    : constant SDL_InitFlags :=
       16#0000_0010#;
    SDL_INIT_VIDEO    : constant SDL_InitFlags :=
       16#0000_0020#;
    SDL_INIT_JOYSTICK : constant SDL_InitFlags :=
       16#0000_0200#;
    SDL_INIT_HAPTIC   : constant SDL_InitFlags :=
       16#0000_1000#;
    SDL_INIT_GAMEPAD  : constant SDL_InitFlags :=
       16#0000_2000#;
    SDL_INIT_EVENTS   : constant SDL_InitFlags :=
       16#0000_4000#;
    SDL_INIT_SENSOR   : constant SDL_InitFlags :=
       16#0000_8000#;
    SDL_INIT_CAMERA   : constant SDL_InitFlags :=
       16#0001_0000#;

    function SDL_Init
       (flags : SDL_InitFlags)
        return C_bool
    with
       Import => True, Convention => C, External_Name => "SDL_Init";

    --  Configuration SDL reads at the moment it builds a subsystem, so a
    --  hint set afterwards is ignored rather than rejected.
    function SDL_SetHint
       (Name  : Interfaces.C.Strings.chars_ptr;
        Value : Interfaces.C.Strings.chars_ptr) return C_bool
    with
       Import => True, Convention => C, External_Name => "SDL_SetHint";

    SDL_HINT_RENDER_DRIVER : constant String := "SDL_RENDER_DRIVER";

    ---------------------------------------------------------------------------
    --  SDL Error Handling
    ---------------------------------------------------------------------------

    --  An SDL call failed in a way the caller cannot carry on from.
    --  Distinct from Constraint_Error, which stays for arguments that are
    --  wrong before SDL is reached. One exception for all of SDL: the
    --  recovery is the same whichever subsystem refused, and the message
    --  names the operation.
    SDL_Error : exception;

    function SDL_GetError return Interfaces.C.Strings.chars_ptr
    with Import => True,
         Convention => C,
         External_Name => "SDL_GetError";

    function SDL_ClearError return C_bool
    with Import => True,
         Convention => C,
         External_Name => "SDL_ClearError";

    ---------------------------------------------------------------------------
    --  SDL Clipboard
    ---------------------------------------------------------------------------

    function SDL_SetClipboardText
      (Text : Interfaces.C.Strings.chars_ptr) return C_bool
    with Import        => True,
         Convention    => C,
         External_Name => "SDL_SetClipboardText";

    function SDL_GetClipboardText return Interfaces.C.Strings.chars_ptr
    with Import        => True,
         Convention    => C,
         External_Name => "SDL_GetClipboardText";

    function SDL_HasClipboardText return C_bool
    with Import        => True,
         Convention    => C,
         External_Name => "SDL_HasClipboardText";

    procedure SDL_free (Mem : Interfaces.C.Strings.chars_ptr)
    with Import        => True,
         Convention    => C,
         External_Name => "SDL_free";

    procedure SDL_free (Mem : System.Address)
    with Import        => True,
         Convention    => C,
         External_Name => "SDL_free";

    ---------------------------------------------------------------------------
    --  SDL Helper Utilities
    ---------------------------------------------------------------------------

    --  Logs a failed call, Result False, with SDL's error text, in a
    --  development build; does nothing in the others. It never raises: a
    --  caller that cannot go on after the failure tests Result itself.
    procedure SDL_Assert (Result : C_bool; Func_Name : String);

end Adi.SDL;
