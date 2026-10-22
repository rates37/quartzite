open! Base
open Quartzite

(** The Terasic DE2-115: a Cyclone IV E EP4CE115 with 18 switches, 4 pushbuttons, 18 red
    LEDs, 9 green LEDs and 8 seven-segment digits. The board also has VGA, SDRAM, SRAM,
    flash, two Ethernet ports, audio, an LCD, and GPIO and HSMC headers.

    The signature is written out in full. A [with module] constraint would seal the
    nested modules: [Device.Pll.t] would differ from [Quartzite_cyclone4.Pll.t], and
    the green LEDs' record fields would be hidden. *)

(** {1 Identity} *)

val name : string
val sanitised_name : string
val device : string

module Device = Quartzite_cyclone4.Device_ep4ce115

(** {1 Clocks} *)

val clocks : Clock.t list
val primary_clock : Clock.t

(** [clk2] and [clk3] as fields of [i.other_clocks]. See [Clocks]. *)
module Clocks = Clocks

(** 50 MHz on CLOCK_50 (the [primary_clock]). *)
val clk1 : Clock.t

(** 50 MHz on CLOCK2_50. Read it as [i.other_clocks.clk2]. *)
val clk2 : Clock.t

(** 50 MHz on CLOCK3_50. Read it as [i.other_clocks.clk3]. *)
val clk3 : Clock.t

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

(** [false]: the digits have seven segments but decimal point is disconnected. *)
val seven_segment_decimal_point : bool

(** {1 Polarity}

    The keys and displays are active low. The top level inverts them, so a design works with
    positive (active high) logic. *)

val keys_active_low : bool
val seven_segment_active_low : bool

(** {1 RTL port names} *)

val seven_segment_port : string

(** {1 Timing} *)

(** False paths for the switches and keys, red LEDs and displays. *)
val sdc_constraints : Sdc.t list

(** {1 Pins} *)

module Pins : sig
  (** Clocks, switches, keys, red LEDs and seven-segment digits.. *)
  val core : Pin.t list

  (** [core] plus the green LEDs. Derived from the peripherals. *)
  val all : Pin.t list

  (** [all] grouped for the .qsf. *)
  val groups : (string * Pin.t list) list
end

(** {1 Peripherals} *)

(** The green LEDs, the GPIO header, VGA, SRAM and SDRAM. See [Peripherals]. *)
module Peripherals = Peripherals

(** {1 Quartus} *)

(** Empty. A Cyclone IV E configures from an external device. See
    [Board_intf.Without_pins.global_assignments]. *)
val global_assignments : (string * string) list

(** Empty. See [Board_intf.Without_pins.raw_qsf_lines]. *)
val raw_qsf_lines : string list

(** Allows AN 447 (code 169177), which every compile for this board reports for the
    3.3 V clock inputs. See [Board_intf.Without_pins.message_policy]. *)
val message_policy : Message_policy.t
