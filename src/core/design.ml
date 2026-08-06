(* design.ml *)
open! Core
open! Hardcaml

(** Everything a design needs for one board, from one functor application.

    {[
      module Board = Design.Make (Quartzite_de10_lite.De10_lite)
      open Board

      let create _scope (i : Signal.t User_application.I.t) =
        { User_application.empty_output with leds = i.switches }
      ;;

      let () = main create
    ]}

    There's deliberately no .mli here. Everything below is an alias to a functor
    application, and writing those out again in a signature would seal them, which is the
    same trap that hides peripheral record fields (see [Board_intf]). *)

module Make (B : Board_intf.S) = struct
  (** The interface designs are written against: positive logic, widths from the
      board. *)
  module User_application = User_application.Make (B)

  (** Maps that interface onto physical pins, and adds the power-on reset. *)
  module Rtl_generator = Rtl_generator.Make (B)

  (** The .qsf, .sdc and .qpf. *)
  module Constraints = Constraints.Make (B)

  module Project = Project.Make (B)

  (** Simulates the whole board, pins and everything, etc. *)
  module Sim = Board_sim.Make (B)

  module Utilities = struct
    include Utilities

    (** A one-cycle pulse at [hz], worked out against the board's primary clock. Raises
        if the period comes to less than a clock cycle instead of quietly rounding to
        something you didn't ask for. *)
    let strobe_hz ~clock ~clear ~hz =
      let period = Time_ns.Span.of_sec (1.0 /. hz) in
      let cycles = Clock.cycles_of_span_exn B.primary_clock period in
      strobe ~clock ~clear ~cycles
    ;;
  end

  (** The usual entry point for an example; see [Project.main]. *)
  let main = Project.main
end
