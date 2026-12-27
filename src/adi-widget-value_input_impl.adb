--  Copyright (C) 2026 Aldo Nicolas Bruno
--  SPDX-License-Identifier: Apache-2.0

pragma Ada_2022;

with Adi.SDL.Events; use Adi.SDL.Events;

package body Adi.Widget.Value_Input_Impl is

   ---------------------------------------------------------------------------
   --  Internal helpers
   ---------------------------------------------------------------------------

   function Clamp (V, Lo, Hi : Value_Type) return Value_Type is
   begin
      if V < Lo then
         return Lo;
      elsif Hi < V then
         return Hi;
      else
         return V;
      end if;
   end Clamp;

   function Is_Numeric_Char (C : Character) return Boolean is
   begin
      return C in '0' .. '9'
        or else C = '-'
        or else C = '+'
        or else (Allow_Decimal and then (C = '.' or else C = 'e' or else C = 'E'));
   end Is_Numeric_Char;

   procedure Update_Text_From_Value (W : in out Value_Input_Widget) is
   begin
      W.Updating_Text := True;
      Set_Text (W, Image (W.Num_Value));
      W.Updating_Text := False;
   end Update_Text_From_Value;

   procedure Fire_Value_Changed (W : in out Value_Input_Widget) is
      H   : constant Widget_Handle := Get_Handle (W);
      Val : constant Value_Type := W.Num_Value;
      procedure Call (CB : Value_Changed_Callback) is
      begin CB (H, Val); end Call;
      procedure Emit is new Value_Changed_Signals.For_Each (Call);
   begin
      Emit (W.Value_Changed);
   end Fire_Value_Changed;

   --  Takes the text as the value, clamped. Text that is not a number
   --  leaves the value as it is, as does the value's own text, which may
   --  show fewer digits than the value has.
   procedure Take_Text (W : in out Value_Input_Widget; Is_Number : out Boolean)
   is
      Text : constant String := Get_Text (W);
   begin
      if Text /= Image (W.Num_Value) then
         W.Num_Value := Clamp (Parse (Text), W.Min_Value, W.Max_Value);
      end if;
      Is_Number := True;
   exception
      when others =>
         Is_Number := False;
   end Take_Text;

   procedure Apply_Step
     (W          : in out Value_Input_Widget;
      Up         : Boolean;
      Multiplier : Float := 1.0)
   is
      Step_F  : constant Float := To_Float (W.Step);
      Range_F : constant Float := To_Float (W.Max_Value - W.Min_Value);
      Inc     : Value_Type;
      Old_Val : constant Value_Type := W.Num_Value;
      Ignored : Boolean;
   begin
      if Step_F > 0.0 then
         Inc := From_Float (Step_F * Multiplier);
      elsif Range_F > 0.0 then
         Inc := From_Float (Range_F / 100.0 * Multiplier);
      else
         return;
      end if;

      Take_Text (W, Ignored);
      W.Num_Value :=
        Clamp ((if Up then W.Num_Value + Inc else W.Num_Value - Inc),
               W.Min_Value, W.Max_Value);
      Update_Text_From_Value (W);
      Mark_Dirty (W);

      if W.Num_Value < Old_Val or else Old_Val < W.Num_Value then
         Fire_Value_Changed (W);
      end if;
   end Apply_Step;

   ---------------------------------------------------------------------------
   --  Public API
   ---------------------------------------------------------------------------

   function Create
     (Min   : Value_Type;
      Max   : Value_Type;
      Value : Value_Type) return Value_Input_Widget_Access
   is
      Result : constant Value_Input_Widget_Access := new Value_Input_Widget;
   begin
      --  Plain values first, so construction shows them in the text
      Result.Min_Value := Min;
      Result.Max_Value := Max;
      Result.Num_Value := Clamp (Value, Min, Max);
      declare
         P : constant access Widget'Class := Result.all'Unchecked_Access;
      begin
         Register_Widget (Widget_Access (P));
      end;
      return Result;
   end Create;

   ---------------
   -- Construct --
   ---------------

   procedure Construct (W : in out Value_Input_Widget) is
   begin
      W.Updating_Text := True;
      Set_Text (W, Image (W.Num_Value));
      W.Updating_Text := False;
   end Construct;

   package Construction is new Setup_Level (Value_Input_Widget, Construct);
   pragma Unreferenced (Construction);

   function Create_Handle
     (Min   : Value_Type;
      Max   : Value_Type;
      Value : Value_Type) return Value_Input_Handle
   is
   begin
      return (Id => Get_Handle (Create (Min, Max, Value).all).Id);
   end Create_Handle;

   function To_Widget_Handle (H : Value_Input_Handle) return Widget_Handle is
   begin
      return (Id => H.Id);
   end To_Widget_Handle;

   function Try_As_Value_Input (H : Widget_Handle) return Value_Input_Handle is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null and then Ptr.all in Value_Input_Widget'Class then
         return (Id => H.Id);
      end if;
      return Null_Value_Input_Handle;
   end Try_As_Value_Input;

   function Is_Valid (H : Value_Input_Handle) return Boolean is
   begin
      return Widget_Stores.Is_Valid (H.Id);
   end Is_Valid;

   function "+" (H : Value_Input_Handle) return Widget_Handle is
   begin
      return To_Widget_Handle (H);
   end "+";

   procedure Set_Part_Styles
     (H : Value_Input_Handle; Styles : Part_Style_Array) is
   begin
      Adi.Widget.Set_Part_Styles (To_Widget_Handle (H), Styles);
   end Set_Part_Styles;

   procedure Set_Value (W : in out Value_Input_Widget; V : Value_Type) is
      Clamped : constant Value_Type := Clamp (V, W.Min_Value, W.Max_Value);
   begin
      W.Num_Value := Clamped;
      Update_Text_From_Value (W);
      Mark_Dirty (W);
   end Set_Value;

   function Get_Value (W : Value_Input_Widget) return Value_Type is
   begin
      return W.Num_Value;
   end Get_Value;

   procedure Set_Range (W : in out Value_Input_Widget;
                         Min, Max : Value_Type) is
   begin
      W.Min_Value := Min;
      W.Max_Value := Max;
      W.Num_Value := Clamp (W.Num_Value, Min, Max);
      Update_Text_From_Value (W);
      Mark_Dirty (W);
   end Set_Range;

   function Get_Min (W : Value_Input_Widget) return Value_Type is
   begin
      return W.Min_Value;
   end Get_Min;

   function Get_Max (W : Value_Input_Widget) return Value_Type is
   begin
      return W.Max_Value;
   end Get_Max;

   procedure Set_Step (W : in out Value_Input_Widget; S : Value_Type) is
   begin
      W.Step := S;
   end Set_Step;

   function Get_Step (W : Value_Input_Widget) return Value_Type is
   begin
      return W.Step;
   end Get_Step;

   procedure Connect_Value_Changed (W  : in out Value_Input_Widget;
                                    CB : Value_Changed_Callback) is
   begin
      W.Value_Changed.Connect (CB);
   end Connect_Value_Changed;

   function Connect_Value_Changed (W  : in out Value_Input_Widget;
                                   CB : Value_Changed_Callback)
      return Value_Changed_Signals.Connection_Id is
   begin
      return W.Value_Changed.Connect (CB);
   end Connect_Value_Changed;

   procedure Disconnect_Value_Changed
     (W : in out Value_Input_Widget;
      Id : Value_Changed_Signals.Connection_Id) is
   begin
      W.Value_Changed.Disconnect (Id);
   end Disconnect_Value_Changed;

   ---------------------------------------------------------------------------
   --  Typed handle method overloads
   ---------------------------------------------------------------------------

   procedure Set_Value (H : Value_Input_Handle; V : Value_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Value (Value_Input_Widget (Ptr.all), V);
      end if;
   end Set_Value;

   function Get_Value (H : Value_Input_Handle) return Value_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Value (Value_Input_Widget (Ptr.all));
      end if;
      return Zero;
   end Get_Value;

   procedure Set_Step (H : Value_Input_Handle; S : Value_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Step (Value_Input_Widget (Ptr.all), S);
      end if;
   end Set_Step;

   function Get_Step (H : Value_Input_Handle) return Value_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Step (Value_Input_Widget (Ptr.all));
      end if;
      return Zero;
   end Get_Step;

   procedure Set_Range (H : Value_Input_Handle; Min, Max : Value_Type) is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Set_Range (Value_Input_Widget (Ptr.all), Min, Max);
      end if;
   end Set_Range;

   function Get_Min (H : Value_Input_Handle) return Value_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Min (Value_Input_Widget (Ptr.all));
      end if;
      return Zero;
   end Get_Min;

   function Get_Max (H : Value_Input_Handle) return Value_Type is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Get_Max (Value_Input_Widget (Ptr.all));
      end if;
      return Zero;
   end Get_Max;

   procedure Connect_Value_Changed
     (H : Value_Input_Handle; CB : Value_Changed_Callback)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Connect_Value_Changed (Value_Input_Widget (Ptr.all), CB);
      end if;
   end Connect_Value_Changed;

   function Connect_Value_Changed
     (H : Value_Input_Handle; CB : Value_Changed_Callback)
      return Value_Changed_Signals.Connection_Id
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         return Connect_Value_Changed (Value_Input_Widget (Ptr.all), CB);
      end if;
      return Value_Changed_Signals.No_Connection;
   end Connect_Value_Changed;

   procedure Disconnect_Value_Changed
     (H : Value_Input_Handle; Id : Value_Changed_Signals.Connection_Id)
   is
      Ptr : constant Widget_Access := Widget_Stores.Get (H.Id);
   begin
      if Ptr /= null then
         Disconnect_Value_Changed (Value_Input_Widget (Ptr.all), Id);
      end if;
   end Disconnect_Value_Changed;

   ---------------------------------------------------------------------------
   --  Overrides
   ---------------------------------------------------------------------------

   overriding procedure On_Text_Input
     (W : in out Value_Input_Widget; Text : String)
   is
      Filtered : String (Text'Range);
      Len      : Natural := 0;
   begin
      for C of Text loop
         if Is_Numeric_Char (C) then
            Len := Len + 1;
            Filtered (Filtered'First + Len - 1) := C;
         end if;
      end loop;

      if Len > 0 then
         Text_Input_Widget (W).On_Text_Input
           (Filtered (Filtered'First .. Filtered'First + Len - 1));
      end if;
   end On_Text_Input;

   overriding procedure On_Key_Down
     (W        : in out Value_Input_Widget;
      Scancode : Adi.SDL.Events.SDL_Scancode;
      Key_Mod  : Adi.SDL.Events.SDL_Keymod;
      Repeat   : Boolean)
   is
   begin
      case Scancode is
         when SDL_SCANCODE_UP =>
            Apply_Step (W, Up => True);
            return;

         when SDL_SCANCODE_DOWN =>
            Apply_Step (W, Up => False);
            return;

         when SDL_SCANCODE_PAGEUP =>
            Apply_Step (W, Up => True, Multiplier => 10.0);
            return;

         when SDL_SCANCODE_PAGEDOWN =>
            Apply_Step (W, Up => False, Multiplier => 10.0);
            return;

         --  Commit, then on to Text_Input, which fires Activated
         when SDL_SCANCODE_RETURN | SDL_SCANCODE_KP_ENTER =>
            declare
               Is_Number : Boolean;
            begin
               Take_Text (W, Is_Number);
               Update_Text_From_Value (W);
               Mark_Dirty (W);
               if Is_Number then
                  Fire_Value_Changed (W);
               end if;
            end;

         when others =>
            null;
      end case;

      --  Forward everything else to Text_Input
      Text_Input_Widget (W).On_Key_Down (Scancode, Key_Mod, Repeat);
   end On_Key_Down;

   overriding procedure On_Focus_Lost (W : in out Value_Input_Widget) is
      Ignored : Boolean;
   begin
      Take_Text (W, Ignored);
      Update_Text_From_Value (W);
      Fire_Value_Changed (W);

      Text_Input_Widget (W).On_Focus_Lost;
   end On_Focus_Lost;

   overriding procedure On_Mouse_Wheel
     (W                : in out Value_Input_Widget;
      Delta_X, Delta_Y : Pixel_Type)
   is
      pragma Unreferenced (Delta_X);
   begin
      case Wheel_Notch (W.Wheel_Accum, Delta_Y) is
         when 1      => Apply_Step (W, Up => True);
         when -1     => Apply_Step (W, Up => False);
         when others => null;
      end case;
   end On_Mouse_Wheel;

end Adi.Widget.Value_Input_Impl;
