(* de10_lite.mli *)
open! Base
open Quartzite

(** The Terasic DE10-Lite: a MAX 10 10M50 with 10 switches, 2 pushbuttons, 10 red LEDs and
    6 seven-segment digits, plus VGA, SDRAM, a GPIO header, an Arduino header and an
    accelerometer.

    Written out rather than as [include Board_intf.S with module Device = ...]. A [with
    module] constraint re-seals: it satisfies the signature but discards the identity of
    the nested modules inside [Device] and each peripheral, so [Device.Pll.t] stops being
    [Max10.Pll.t] and a peripheral's [I] and [O] record fields become invisible. The
    module {i alias} declarations below keep every identity intact, which is what lets a
    user write a design against [Vga.O]. [Test_de10_lite] checks both properties.

    Conformance with [Board_intf.S] is enforced by [Board.Make] in the implementation. *)

(** {1 Identity} *)

val name : string
val sanitised_name : string
val device : string

module Device = Quartzite_max10.Device_10m50

(** {1 Clocks} *)

val clocks : Clock.t list
val primary_clock : Clock.t

(** [clk2] and [adc_clk] under the names a design types them as. See [Clocks]. *)
module Clocks = Clocks

(** The 50 MHz oscillator (the [primary_clock]). *)
val clk1 : Clock.t

(** A second 50 MHz oscillator independent of [clk1]. Reached from a design as
    [i.other_clocks.clk2]. *)
val clk2 : Clock.t

(** 10 MHz, dedicated to the on-die ADC. Reached from a design as
    [i.other_clocks.adc]. *)
val adc_clk : Clock.t

(** [\[\]]: the three oscillators are separate crystals, so each is analysed on its own
    and no path between two of them is analysed at all. A design carrying a signal from
    one to another must resynchronise it with [Utilities.synchronizer]. *)
val related_clock_groups : Clock.t list list

(** {1 Fixed peripherals} *)

module Switches : Hardcaml.Interface.S with type 'a t = 'a
module Keys : Hardcaml.Interface.S with type 'a t = 'a
module Leds : Hardcaml.Interface.S with type 'a t = 'a

(** {1 Counts. Zero means the board lacks it entirely.} *)

val num_switches : int
val num_keys : int
val num_leds : int
val num_seven_segment : int

(** [true]: every digit has a decimal point. *)
val seven_segment_decimal_point : bool

(** {1 Polarity. Handled by the drivers; users see active-high.} *)

val keys_active_low : bool
val seven_segment_active_low : bool

(** {1 RTL port names} *)

val seven_segment_port : string

(** {1 Timing} *)

(** False paths for the switches and keys, which are mechanical, and for the LEDs and
    displays, which a human looks at. *)
val sdc_constraints : Sdc.t list

(** {1 Pins} *)

module Pins : sig
  (** Clocks, switches, keys, LEDs and seven-segment: what every design gets. *)
  val core : Pin.t list

  (** [core] plus the pins of every peripheral that is wired up. Derived, so it cannot
      be misaligned with the peripherals. *)
  val all : Pin.t list

  (** [all], partitioned for readable [.qsf] output. *)
  val groups : (string * Pin.t list) list
end

(** {1 Peripherals} *)

(** VGA, SDRAM, the GPIO and Arduino headers and the accelerometer, as one interface. See
    [Peripherals]. *)
module Peripherals = Peripherals

(** {1 Quartus} *)

(** ENABLE_CONFIGURATION_PINS and ENABLE_BOOT_SEL_PIN, both OFF. See
    [Board_intf.Without_pins.global_assignments]. *)
val global_assignments : (string * string) list

(** Empty. See [Board_intf.Without_pins.raw_qsf_lines]. *)
val raw_qsf_lines : string list

(** Allows AN 447 (code 169177), raised for the 3.3 V I/O. Every compile for this board
    emits it. See [Board_intf.Without_pins.message_policy]. *)
val message_policy : Message_policy.t
