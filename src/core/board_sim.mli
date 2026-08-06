(* board_sim.mli *)
open! Core
open Hardcaml

(** Simulates a board.

    What gets simulated is [Rtl_generator.Top], the real top level with its physical pins,
    not the design on its own. That matters: everything between a design and the pins —
    the key inversion, the way a glyph is packed into a display port, the power-on reset —
    only exists in the wrapper, so simulating the design alone would test none of it.

    The interface is [Board_intf.Runtime], so it reads like the board rather than like a
    netlist: press a key, read a display as a character. *)

module Make (B : Board_intf.S) : sig
  include Board_intf.Runtime

  (** Nothing has been clocked yet, so the power-on reset is still asserted and the
      switches are down. Reset is not run for you; a test that wants to watch what happens
      during reset needs it that way. Call [release_reset] first otherwise.

      [waves] records a waveform, which costs time and memory, so it is off by default. *)
  val create : ?waves:bool -> Rtl_generator.Make(B).User_application.create_fn -> t

  val cycles : t -> int -> unit

  (** Runs just enough cycles for the power-on reset to finish. *)
  val release_reset : t -> unit

  (** The board drawn as text, sized from the board's own counts:

      {v
        SW    ▼▲▼▲▼▲▼▲▼▲      LEDR  ○●○●○●○●○●
        KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][4][2]
      v}

      Highest index on the left, so this reads the way the board looks and the way you
      write a bit literal. A failing expect test then shows a board rather than a bit
      vector. *)
  val to_ascii : t -> string

  (** [None] unless [create] was passed [~waves:true]. *)
  val waveform : t -> Hardcaml_waveterm_cyclesim.Waveform.t option

  (** The raw pin values, for testing the wrapper itself rather than a design. Everything
      here is as driven, so it is active low wherever the board is. *)
  module Physical : sig
    val switches : t -> Bits.t
    val keys : t -> Bits.t
    val leds : t -> Bits.t

    (** [display t i] is the 8-bit port for digit [i], decimal point in bit 7. *)
    val display : t -> int -> Bits.t
  end
end
