(* rtl_generator.mli *)
open! Base
open Hardcaml

(** The physical top level, and the only place a board's electrical conventions are
    applied.

    [User_application] is positive logic with widths from the board. The pins are neither:
    a key reads low when pressed on a DE board, a common-anode display lights a segment on
    a zero, and the decimal point shares a port with the seven segments. [Make (B)] builds
    the module that sits between the two, with the port names the board declares, and
    [create] is where the conversion happens.

    {2 Polarity}

    Keys are de-inverted on the way in where [B.keys_active_low]. Displays are inverted on
    the way out where [B.seven_segment_active_low]. Nothing else in the library inverts
    anything, so a design and a simulation of it see pressed as 1 and a lit segment as 1
    whatever the board does. A [~:] anywhere outside [create] is a second copy of this
    rule and will disagree with it eventually.

    {2 Display packing}

    Each glyph becomes one port of [display_bits] bits: the seven segments, with the
    decimal point as bit 7 on a board that wires one. [Seven_segment.to_char] decodes that
    layout, so a test can assert a display reads [4] rather than compare bit patterns.

    {2 Reset}

    [create] drives [User_application.I.clear] from [Reset.power_on] on the primary clock:
    a counter that saturates after [power_on_reset_cycles] and holds [clear] high until
    then. That works because Intel FPGAs initialise every register at configuration, so
    the counter starts from a known value. It is not valid for a domain clocked by a PLL
    output, whose registers are not clocked until the PLL locks. Such a domain takes
    [Reset.synchronize] instead, which [Pll.create] returns.

    Only the primary clock's domain gets a clear. [I.other_clocks] arrives with none, and
    anything crossing from one oscillator to another needs a synchroniser of its own. *)

module Make (B : Board_intf.S) : sig
  module User_application : module type of User_application.Make (B)

  (** The name of the generated module, and of the [.v] file it goes in. The [.qsf] has to
      give the same string as TOP_LEVEL_ENTITY, so [Project] and [Constraints] take it
      from here. *)
  val top_name : string

  (** The width of one seven-segment port: 8 where the board wires a decimal point, 7
      otherwise. *)
  val display_bits : int

  (** How many cycles of the primary clock [clear] stays high after configuration.
      Exposed so [Board_sim.release_reset] does not have to repeat the number. *)
  val power_on_reset_cycles : int

  (** The top level's ports, in the board's spellings.

      The shape comes from the ppx and the names from [Interface.Update], fed from
      [B.clocks], [B.Switches] and the rest, which is why a board declares port names at
      all. The records are left transparent because [Board_sim] reads them by field. *)
  module Top : sig
    module I : sig
      type 'a t =
        { clocks : 'a list
          (** One port per board oscillator, in the order [B.clocks] lists them. *)
        ; switches : 'a B.Switches.t
        ; keys : 'a B.Keys.t (** As wired, so active low on a board that says so. *)
        ; peripherals : 'a B.Peripherals.I.t
        }
      [@@deriving sexp_of]

      include Interface.S with type 'a t := 'a t
    end

    module O : sig
      type 'a t =
        { leds : 'a B.Leds.t
        ; seven_segment : 'a list
          (** One packed port per digit, [display_bits] wide, inverted on a common-anode
              board. *)
        ; peripherals : 'a B.Peripherals.O.t
        }
      [@@deriving sexp_of]

      include Interface.S with type 'a t := 'a t
    end
  end

  (** Runs a design inside the top level: routes the clocks, builds the power-on reset,
      applies the polarity and packs the displays.

      Raises if the design returns a number of glyphs other than [B.num_seven_segment], or
      if the board asks for a clock it does not declare. *)
  val create
    :  User_application.create_fn
    -> Scope.t
    -> Signal.t Top.I.t
    -> Signal.t Top.O.t

  (** Elaborates the design into a circuit named [top_name], returning the scope it was
      elaborated in and what the design contributed to the build.

      The contributions come out of elaboration rather than from a declaration, because a
      driver contributes as it builds signals: the [.qip] a design needs is known only
      once the design has been run. *)
  val circuit : User_application.create_fn -> Circuit.t * Scope.t * Build_inputs.t

  (** [circuit], with the Verilog written to [output_mode]. Returns the same
      [Build_inputs.t]. *)
  val generate : User_application.create_fn -> Rtl.Output_mode.t -> Build_inputs.t
end
