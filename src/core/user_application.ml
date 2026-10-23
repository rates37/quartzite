open! Base
open Hardcaml

module Make (B : Board_intf.S) = struct
  (* Board ports are named after the pins ("sw", "key") *)
  module Logical
      (X : Interface.S)
      (Name : sig
         val name : string
       end) =
    Interface.Update
      (X)
      (struct
        let port_names_and_widths = X.map X.port_widths ~f:(fun width -> Name.name, width)
      end)

  module Switches =
    Logical
      (B.Switches)
      (struct
        let name = "switches"
      end)

  module Buttons =
    Logical
      (B.Keys)
      (struct
        let name = "buttons"
      end)

  module Leds =
    Logical
      (B.Leds)
      (struct
        let name = "leds"
      end)

  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; other_clocks : 'a B.Clocks.t [@rtlprefix "clock_"]
      ; switches : 'a Switches.t
      ; buttons : 'a Buttons.t
      ; peripherals : 'a B.Peripherals.I.t
      }
    [@@deriving sexp_of, hardcaml]
  end

  module O = struct
    type 'a t =
      { leds : 'a Leds.t
      ; seven_segment : 'a Seven_segment.t list
            [@length B.num_seven_segment] [@rtlprefix "hex_"]
      ; peripherals : 'a B.Peripherals.O.t
      }
    [@@deriving sexp_of, hardcaml]

    let update_peripherals t ~f = { t with peripherals = f t.peripherals }
  end

  (* Mapping [port_widths] gives a zero of the appropriate width for every field
     including the peripheral interfaces, display list, etc. *)
  let empty_output = O.map O.port_widths ~f:Signal.zero

  type create_fn = Scope.t -> Signal.t I.t -> Signal.t O.t

  let hierarchical ?(name = "user_application") create scope input =
    let module Hierarchy = Hierarchy.In_scope (I) (O) in
    Hierarchy.hierarchical ~scope ~name create input
  ;;
end
