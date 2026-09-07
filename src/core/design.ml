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

    There's no .mli here. Everything below is an alias to a functor application, and
    writing those out again in a signature would seal them, which is the same trap
    that hides peripheral record fields (see [Board_intf]). *)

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

  (** Helpers that take the clock they run against as [clock_spec], so pass
      [primary_clock] below, or whatever a design was built for. *)
  module Utilities = Utilities

  (** The board's own clocks. A design takes [?clock_spec] and defaults it to
      [primary_clock], which makes it testable against a slower clock

      {[
        let create ?(clock_spec = Board.primary_clock) _scope i =
          let tick = Utilities.strobe_hz ~clock_spec ~clock:i.clock ~clear:i.clear ~hz:1.0 in
          ...
      ]}

      Re-exported here so that reads as written, rather than needing the board module by
      name a second time. *)
  let clocks = B.clocks

  let primary_clock = B.primary_clock

  (** The usual entry point for an example; see [Project.main]. *)
  let main = Project.main
end
