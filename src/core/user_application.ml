(* user_application.ml *)
open! Base
open Hardcaml

module Make (B : Board_intf.S) = struct
  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; switches : 'a [@bits B.num_switches]
      ; buttons : 'a [@bits B.num_keys]
      ; peripherals : 'a B.Peripherals.I.t [@rtlprefix B.Peripherals.prefix]
      }
    [@@deriving sexp_of, hardcaml]
  end

  module O = struct
    type 'a t =
      { leds : 'a [@bits B.num_red_leds]
      ; seven_segment : 'a Seven_segment.t list
            [@length B.num_seven_segment] [@rtlprefix "hex_"]
      ; peripherals : 'a B.Peripherals.O.t [@rtlprefix B.Peripherals.prefix]
      }
    [@@deriving sexp_of, hardcaml]
  end

  (* Note this maps over [port_widths] rather than over a [t] of signals. Mapping the
     widths is what gives a correctly sized zero for every field, including the nested
     peripheral interfaces and the list of displays. *)
  let empty_output = O.map O.port_widths ~f:Signal.zero

  type create_fn = Scope.t -> Signal.t I.t -> Signal.t O.t

  let hierarchical ?(name = "user_application") create scope input =
    let module Hierarchy = Hierarchy.In_scope (I) (O) in
    Hierarchy.hierarchical ~scope ~name create input
  ;;
end
