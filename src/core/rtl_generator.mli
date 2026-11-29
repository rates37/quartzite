open! Base
open Hardcaml

(** The generated top level module.

    [User_application] is positive logic with widths from the board. The pins are mixed:
    keys might be active low, seven-segment digits are common-anode, switches active 
    high, and so on. [Make (B)] builds the module between the two, with the port names
    the board declares, and [create] performs the conversion.

    {2 Polarity}

    Keys are de-inverted on the way in when [B.keys_active_low]. Displays are inverted on
    the way out when [B.seven_segment_active_low]. Nothing else in the library inverts
    anything, so a design and its simulation have pressed as 1 and a lit segment as 1. A
    [~:] outside [create] will disagree with it, so don't do that.

    {2 Display packing}

    Each glyph becomes one port of [display_bits] bits: the seven segments, with the
    decimal point as bit 7 if the board wires one. [Seven_segment.to_char] decodes that
    layout, so tests can assert a display reads [4] instead of comparing bit patterns.

    {2 Reset}

    [create] drives [User_application.I.clear] from [Reset.power_on] on the primary clock.
    The counter saturates after [power_on_reset_cycles] and holds [clear] high until then.
    This works because Intel FPGAs initialise every register at configuration, so the
    counter starts from a known value. It does not work for a domain clocked by a PLL
    output, whose registers are not clocked until the PLL locks. Those domains use
    [Reset.synchronize], which [Pll.create] returns.

    Only the primary clock's domain gets a clear. [I.other_clocks] has none. A path
    from one oscillator to another needs its own synchroniser. *)

module Make (B : Board_intf.S) : sig
  module User_application : module type of User_application.Make (B)

  (** The name of the generated module and of its .v file. The .qsf must give the same
      string as TOP_LEVEL_ENTITY, so [Project] and [Constraints] read it from here. *)
  val top_name : string

  (** The name of the [Tristate_wrapper] module around [top_name], and of its .v file.
      The wrapper is Quartus's top-level entity unless the design names its own. *)
  val wrapper_name : string

  (** The wrapper's ports, each with its width, for a design that uses every pin. *)
  val pin_ports : (string * int) list

  (** The wrapper for an elaborated design: its ports are the pins [circuit] reads, the
      pins of every output, and the bidirectional pins it drives or reads. [scope] is the
      one [circuit] was elaborated in, so the search reaches into a design wrapped in
      [User_application.hierarchical]. [instances] and [core_ports] are the design's
      [Wrapper_instance]s and the ports it added with [Core_port]: see
      [Tristate_wrapper.create]. [circuit] below passes both. *)
  val wrapper
    :  ?instances:Wrapper_instance.t list
    -> ?core_ports:(string * int) list
    -> Circuit.t
    -> Scope.t
    -> Tristate_wrapper.t

  (** The width of one seven-segment port: 8 on a board that wires a decimal point, 7
      otherwise. *)
  val display_bits : int

  (** The number of primary clock cycles [clear] stays high after configuration. Exposed so
      [Board_sim.release_reset] does not repeat the number. *)
  val power_on_reset_cycles : int

  (** The top level's ports.

      The shape comes from the ppx and the names from [Interface.Update], fed from
      [B.clocks], [B.Switches] and the rest. That's why boards declares port names. The
      records stay transparent because [Board_sim] reads them by field. *)
  module Top : sig
    module I : sig
      type 'a t =
        { clocks : 'a list
          (** One port per board oscillator, in the order of [B.clocks]. *)
        ; switches : 'a B.Switches.t
        ; keys : 'a B.Keys.t (** As wired so active low on a board that says so. *)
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
              display. *)
        ; peripherals : 'a B.Peripherals.O.t
        }
      [@@deriving sexp_of]

      include Interface.S with type 'a t := 'a t
    end
  end

  (** Runs a design inside the top level: routes the clocks, builds the power-on reset,
      applies the polarity and packs the displays.

      Raises if the design returns a number of glyphs other than [B.num_seven_segment], or
      if the board uses a clock missing from its [clocks] list. *)
  val create
    :  User_application.create_fn
    -> Scope.t
    -> Signal.t Top.I.t
    -> Signal.t Top.O.t

  (** Elaborates the design into a circuit named [top_name]. Returns the scope it was
      elaborated in and what the design contributed to the build.

      The contributions also contain the [wrapper] as a generated .v file, its
      VERILOG_FILE assignment and its TOP_LEVEL_ENTITY, and the pins it leaves off. A design
      that names its own top-level entity doesn't get a wrapper, and keeps every pin. On a
      board with [tristate_ports], that raises, since only the wrapper gives those pins an
      [inout] port.

      The contributions come out of elaboration because a driver contributes while it
      builds signals. The .qip a design needs is known only once the design has run.

      Raises if the design's block RAM memories together exceed the part (see
      [Memory.check_design_fits]). *)
  val circuit : User_application.create_fn -> Circuit.t * Scope.t * Build_inputs.t

  (** [circuit] with the Verilog written to [output_mode]. Returns the same
      [Build_inputs.t]. *)
  val generate : User_application.create_fn -> Rtl.Output_mode.t -> Build_inputs.t

  (** Hardcaml's estimate of the resources [circuit] uses (without running Quartus): the
      bits of logic (adders, comparators and multiplexers), the registers, and each memory
      Hardcaml infers.

      A vendor primitive, such as the PLL, a block RAM from [Memory] or the JTAG IP, is an
      instantiation that Hardcaml can't elaborate/evaluate. The estimate lists it by name
      under [instantiations] and does not count what it uses. The fit report from Quartus
      has the real numbers. *)
  val utilization : User_application.create_fn -> Circuit_utilization.t
end
