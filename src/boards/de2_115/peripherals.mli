open! Base
open Hardcaml
open Quartzite

(** The DE2-115's peripherals beyond the switches, keys, red LEDs and displays.

    A design drives them through [peripherals]:

    {[
      { empty_output with peripherals = { green_leds = { leds = i.switches.:[8, 0] } } }
    ]}

    Both records are transparent. Sealing either with [Interface.S] alone would hide its
    fields from a design. *)

(** The nine green LEDs, LEDG0 to LEDG8 on the board and port [ledg] in the Verilog. Active
    high. *)
module Green_leds : sig
  val num_leds : int

  module I = Interface.Empty

  module O : sig
    type 'a t = { leds : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** The green LEDs' pins. *)
  val pin_groups : (string * Pin.t list) list

  (** A false path to the green LEDs. *)
  val sdc_constraints : Sdc.t list
end

module I = Interface.Empty

module O : sig
  type 'a t = { green_leds : 'a Green_leds.O.t } [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
