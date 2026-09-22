open! Core

module type Clocks = sig
  include Hardcaml.Interface.S

  val clocks : Clock.t t
end

module No_other_clocks : Clocks = struct
  include Hardcaml.Interface.Empty

  let clocks = None
end

module Port (P : sig
    val name : string
    val width : int
  end) : Hardcaml.Interface.S with type 'a t = 'a = struct
  module Pre = struct
    type 'a t = 'a [@@deriving sexp_of]

    let port_names_and_widths = P.name, P.width
    let iter t ~f = f t
    let iter2 a b ~f = f a b
    let map t ~f = f t
    let map2 a b ~f = f a b
    let to_list t = [ t ]
  end

  include Pre
  include Hardcaml.Interface.Make (Pre)
end

module type Without_pins = sig
  val name : string
  val device : string

  module Device : Device_intf.S

  val clocks : Clock.t list
  val primary_clock : Clock.t

  module Clocks : Clocks

  val related_clock_groups : Clock.t list list

  module Switches : Hardcaml.Interface.S
  module Keys : Hardcaml.Interface.S
  module Leds : Hardcaml.Interface.S

  val num_seven_segment : int
  val seven_segment_decimal_point : bool
  val keys_active_low : bool
  val seven_segment_active_low : bool
  val seven_segment_port : string
  val sdc_constraints : Sdc.t list

  module Peripherals : Peripheral.S

  val global_assignments : (string * string) list
  val raw_qsf_lines : string list
  val message_policy : Message_policy.t
end

module type Basic = sig
  include Without_pins

  module Pins : sig
    val core : Pin.t list
  end
end

module type S = sig
  include Without_pins

  val sanitised_name : string
  val num_switches : int
  val num_keys : int
  val num_leds : int

  module Pins : sig
    val core : Pin.t list
    val all : Pin.t list
    val groups : (string * Pin.t list) list
  end
end

module type Runtime = sig
  type t

  val set_switch : t -> int -> bool -> unit
  val set_switches : t -> int -> unit
  val press : ?bounce:Time_ns.Span.t -> t -> int -> unit
  val release : ?bounce:Time_ns.Span.t -> t -> int -> unit
  val elapse : t -> Time_ns.Span.t -> unit
  val leds : t -> bool array
  val displays : t -> char option array
end
