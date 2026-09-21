(* de2_115.mli *)
open! Base
open Quartzite

(** The Terasic DE2-115: a Cyclone IV E EP4CE115 with 18 switches, 4 pushbuttons, 18 red
    LEDs, 9 green LEDs and 8 seven-segment digits. The board also has VGA, SDRAM, SRAM,
    flash, two Ethernet ports, audio, an LCD and GPIO and HSMC headers.

    Written out rather than as [include Board_intf.S with module Device = ...], for the
    reason [De10_lite] gives: a [with module] constraint discards the identity of the
    modules nested inside [Device] and [Peripherals], so [Device.Pll.t] stops being
    [Quartzite_cyclone4.Pll.t] and the green LEDs' record fields become invisible.
    [Test_de2_115] checks both.

    Conformance with [Board_intf.S] is enforced by [Board.Make] in the implementation. *)

(** {1 Identity} *)

val name : string
val sanitised_name : string
val device : string

module Device = Quartzite_cyclone4.Device_ep4ce115

(** {1 Clocks} *)

val clocks : Clock.t list
val primary_clock : Clock.t

(** [clk2] and [clk3] under the names a design types them as. See [Clocks]. *)
module Clocks = Clocks

(** 50 MHz on CLOCK_50 (the [primary_clock]). *)
val clk1 : Clock.t

(** 50 MHz on CLOCK2_50. Reached from a design as [i.other_clocks.clk2]. *)
val clk2 : Clock.t

(** 50 MHz on CLOCK3_50. Reached from a design as [i.other_clocks.clk3]. *)
val clk3 : Clock.t

(** [\[\]]: the three oscillators are separate crystals of the same nominal frequency, so
    each is analysed on its own and no path between two of them is analysed at all. A
    design carrying a signal from one to another must resynchronise it with
    [Utilities.synchronizer]. *)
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

(** [false]: the digits have seven segments and no decimal point. *)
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
  (** Clocks, switches, keys, red LEDs and seven-segment: what every design gets. *)
  val core : Pin.t list

  (** [core] plus the green LEDs. Derived, so it cannot be misaligned with the
      peripherals. *)
  val all : Pin.t list

  (** [all], partitioned for readable [.qsf] output. *)
  val groups : (string * Pin.t list) list
end

(** {1 Peripherals} *)

(** The green LEDs. See [Peripherals]. *)
module Peripherals = Peripherals

(** {1 Quartus} *)

(** Empty. Cyclone IV E configures from an external device, so it has no equivalent of the
    MAX 10 configuration settings the DE10-Lite sets. See
    [Board_intf.Without_pins.global_assignments]. *)
val global_assignments : (string * string) list

(** Empty. See [Board_intf.Without_pins.raw_qsf_lines]. *)
val raw_qsf_lines : string list

(** Allows AN 447 (code 169177), raised for the three 3.3 V clock inputs. Every compile
    for this board emits it. See [Board_intf.Without_pins.message_policy]. *)
val message_policy : Message_policy.t
