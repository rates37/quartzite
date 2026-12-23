open! Base
open Quartzite

(** The Terasic DE10-Lite: a MAX 10 10M50 with 10 switches, 2 pushbuttons, 10 red LEDs and
    6 seven-segment digits, plus VGA, SDRAM, a GPIO header, an Arduino header and an
    accelerometer.

    The signature is written out in full. [include Board_intf.S with module Device = ...]
    would satisfy the signature but seal the nested modules: [Device.Pll.t] would differ
    from [Quartzite_max10.Pll.t], and a peripheral's [I] and [O] record fields would be
    hidden. The module aliases below keep both identities, so a design can be written
    against a peripheral's record fields. [Test_de10_lite] checks both.

    [Board.Make] in the implementation checks conformance with [Board_intf.S]. *)

(** {1 Identity} *)

val name : string
val sanitised_name : string
val device : string

module Device = Quartzite_max10.Device_10m50

(** {1 Clocks} *)

val clocks : Clock.t list
val primary_clock : Clock.t

(** [clk2] and [adc_clk] as fields of [i.other_clocks]. See [Clocks]. *)
module Clocks = Clocks

(** 50 MHz (the [primary_clock]). *)
val clk1 : Clock.t

(** Second 50 MHz oscillator, independent of [clk1]. Read it as
    [i.other_clocks.clk2]. *)
val clk2 : Clock.t

(** 10 MHz, for the on-die ADC. Read it as [i.other_clocks.adc]. *)
val adc_clk : Clock.t

(** The ADC input the Arduino header's analogue pin A[n] reaches, for [n] from 0 to 5:
    A0 is ADC1IN1, through to A5 on ADC1IN6. Raises for any other [n]. *)
val arduino_analog : int -> Adc_intf.Channel.t

(** The voltage at an Arduino analogue pin over the voltage the ADC reads: a divider on
    the board halves it, so the pins take 0 to 5 V against the ADC's 2.5 V full scale.
    Multiply [Adc.to_millivolts] by this for the voltage at the pin. *)
val arduino_analog_divider : int

(** Empty. The three oscillators are separate, so no path between two of them is
    analysed. A signal crossing from one to another must go through
    [Utilities.synchronizer]. *)
val related_clock_groups : Clock.t list list

(** {1 Fixed peripherals} *)

module Switches : Hardcaml.Interface.S with type 'a t = 'a
module Keys : Hardcaml.Interface.S with type 'a t = 'a
module Leds : Hardcaml.Interface.S with type 'a t = 'a

(** {1 Counts} *)

val num_switches : int
val num_keys : int
val num_leds : int
val num_seven_segment : int

(** [true]: every digit has a controllable decimal point. *)
val seven_segment_decimal_point : bool

(** {1 Polarity}

    Keys and hex displays are active low. The top level inverts them, so designs work in
    positive (active high) logic. *)

val keys_active_low : bool
val seven_segment_active_low : bool

(** {1 RTL port names} *)

val seven_segment_port : string

(** {1 Timing} *)

(** False paths for switches and keys inputs, which are mechanical, and for the LEDs and
    displays outputs. *)
val sdc_constraints : Sdc.t list

(** {1 Pins} *)

module Pins : sig
  (** Clocks, switches, keys, LEDs and seven-segment digits. *)
  val core : Pin.t list

  (** [core] plus the pins of each wired-up peripheral. *)
  val all : Pin.t list

  (** [all], grouped for the .qsf. *)
  val groups : (string * Pin.t list) list
end

(** {1 Peripherals} *)

(** The GPIO and Arduino headers, VGA, SDRAM and the accelerometer. See [Peripherals]. *)
module Peripherals = Peripherals

(** {1 Quartus} *)

(** ENABLE_CONFIGURATION_PINS and ENABLE_BOOT_SEL_PIN, both OFF. See
    [Board_intf.Without_pins.global_assignments]. *)
val global_assignments : (string * string) list

(** Empty. See [Board_intf.Without_pins.raw_qsf_lines]. *)
val raw_qsf_lines : string list

(** Allows AN 447 (code 169177), which every compile for this board reports because the I/O
    runs at 3.3 V. See [Board_intf.Without_pins.message_policy]. *)
val message_policy : Message_policy.t
