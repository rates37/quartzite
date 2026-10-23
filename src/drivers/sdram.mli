open! Base
open Hardcaml
open Quartzite

(** SDRAM controller in Hardcaml, the clocks it needs, and a model of the chip for
    simulations.

    The controller serves one access at a time: ACTIVE, READ or WRITE, then PRECHARGE, with
    every gap counted in cycles from the chip's timing numbers. It does not keep a row open
    between accesses, so its throughput is one access every 8 or so cycles, about 25 MB/s at
    100 MHz with a 16-bit chip. Refresh comes between accesses.

    {[
      let clocks = Sdram.Clock.create (module Device.Pll) scope ~reference:(primary_domain i) in
      let response, pins = Peripherals.Sdram.create clocks request ~dq:i.peripherals.sdram in
    ]}

    {2 Clocks}

    [Clock.create] makes two 100 MHz clocks from one PLL: one for the controller, and one for
    the chip's clock pin, 3 ns earlier. The chip's clock leaves the FPGA through an output
    pin, which delays it, and the shift brings the chip's edge back near the controller's.
    The design's requests run on [Clock.domain].

    {2 Timing constraints}

    [create] declares [dram_clk] as a clock generated from the PLL output that drives it and
    checks every pin against it: an output delay on the address, command, byte mask + data
    pins from the chip's setup / hold times, and an input delay on the data pins from its
    access and output hold times. Read data is captured on the controller's second clock
    edge after the chip's. Each register on a pin is placed in the pin's I/O cell.

    {2 Simulation}

    Cyclesim has one clock, so in simulation both clocks are the simulation's clock. [Model]
    is the chip: it checks each command against the chip's timing and its power-up sequence
    and raises on a violation. *)

(** A chip's timing. Times are in nanoseconds unless the field's name or comment says
    otherwise. *)
module Chip : sig
  type t =
    { t_rcd : float (** ACTIVE to READ or WRITE *)
    ; t_rp : float (** PRECHARGE to ACTIVE *)
    ; t_ras : float (** ACTIVE to PRECHARGE, minimum *)
    ; t_rc : float (** ACTIVE to ACTIVE in one bank, and REFRESH to REFRESH *)
    ; t_wr : float (** The last data written to PRECHARGE *)
    ; t_mrd : float (** LOAD MODE REGISTER to the next command *)
    ; t_ac : float (** Clock to data out at the CAS latency used *)
    ; t_oh : float (** Data out hold after the clock *)
    ; t_setup : float (** Address, command and data setup to the clock *)
    ; t_hold : float (** Address, command and data hold after the clock *)
    ; refresh_rows : int (** Rows to refresh in each [refresh_period_ms] *)
    ; refresh_period_ms : float
    ; power_up_us : float (** The wait before the first command *)
    ; power_up_refreshes : int (** AUTO REFRESH commands in the power-up sequence *)
    }
  [@@deriving sexp_of]

  (** The ISSI IS42S16320D in its -7 speed grade at CAS latency 3, as on the DE10-Lite,
      from the datasheet (rev. 00B, AC electrical characteristics). [t_rp] and [t_rcd] are
      the -6 grade's 18 ns. [t_rc] covers REFRESH to REFRESH as well. Power-up uses the
      datasheet figure's 200 us and 8 refreshes (the larger). *)
  val is42s16320d_7 : t
end

(** The SDRAM clocks. *)
module Clock : sig
  type t

  (** The controller's clock is 100 MHz, and the chip's clock 100 MHz shifted by
      [chip_shift_ns], default -3.0. [instance] names the PLL (default ["sdram_pll"]). Adds
      [Sdc.Asynchronous_clock_groups] between [reference]'s clock and the controller's.
      Raises if the PLL cannot make 100 MHz from [reference]. *)
  val create
    :  (module Pll_intf.S)
    -> ?instance:string
    -> ?chip_shift_ns:float
    -> Scope.t
    -> reference:Domain.t
    -> t

  (** One clock for both. No constraints. *)
  val of_domain : Domain.t -> t

  (** The controller's domain. Its clear is held until the PLL locks. *)
  val domain : t -> Domain.t

  (** The signal for the chip's clock pin. *)
  val chip_clock : t -> Signal.t
end

(** Allows 15064, which every design driving the SDRAM raises: the PLL output reaches
    [dram_clk] through ordinary routing. Combine it into the design's policy. *)
val message_policy : Message_policy.t

module Make (_ : sig
    val data_bits : int
    val row_bits : int
    val column_bits : int
    val bank_bits : int
    val chips : int
    val cas_latency : int
    val chip : Chip.t

    (** Every pin with ports named [dram_addr], [dram_ba], [dram_cas_n], [dram_cke],
        [dram_clk], [dram_cs_n], [dram_dq], [dram_dqm], [dram_ras_n], and [dram_we_n]. *)
    val pins : Pin.t list
  end) : sig
  (** The width of a word address. Each word is [data_bits] wide. *)
  val address_bits : int

  val capacity_bytes : int

  (** A request taken on a cycle where [valid] and [Response.ready] are both high.
      [address] is a word address. [byteenable] has one bit per byte of [writedata] and
      a read ignores it. *)
  module Request : sig
    type 'a t =
      { valid : 'a
      ; write : 'a
      ; address : 'a
      ; writedata : 'a
      ; byteenable : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** [readdatavalid] is high for one cycle with each read's data in the order the reads
      were taken. [ready] is low while an access, a refresh, or the power-up sequence is in
      progress. *)
  module Response : sig
    type 'a t =
      { readdata : 'a
      ; readdatavalid : 'a
      ; ready : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** The data pins as the design reads them, [dram_dq_i]. *)
  module I : sig
    type 'a t = { dq : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { addr : 'a
      ; ba : 'a
      ; cas_n : 'a
      ; cke : 'a
      ; clk : 'a
      ; cs_n : 'a
      ; dq : 'a (** [dram_dq_o] *)
      ; dq_oe : 'a (** [dram_dq_oe], one bit per data pin *)
      ; dqm : 'a
      ; ras_n : 'a
      ; we_n : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val pin_groups : (string * Pin.t list) list

  (** Empty. The constraints name the PLL's clocks, so [create] contributes them. *)
  val sdc_constraints : Sdc.t list

  (** [dram_dq]. Joined from [I.dq], [O.dq] and [O.dq_oe]. *)
  val tristate_ports : Tristate_wrapper.Port.t list

  (** The controller on [Clock.domain clocks]. [dq] is the data pins' input from the
      board's peripheral inputs. Raises if the request has the wrong widths. *)
  val create
    :  Clock.t
    -> Signal.t Request.t
    -> dq:Signal.t I.t
    -> Signal.t Response.t * Signal.t O.t

  (** The controller from Intel: [altera_avalon_new_sdram_controller], generated by
      Platform Designer during the compile.

      The IP drives its data pins through an [inout], which a Hardcaml core cannot have. It
      therefore sits in the generated pin wrapper beside the core, as a [Wrapper_instance],
      and the request crosses to it through [Core_port]s. Its timing parameters come from
      [chip].

      [create] takes the same request and gives the same response as the native
      controller's [create], so a design swaps between the two by changing that call.
      Its pins and constraints are the same. The [O.t] it returns drives only [dram_clk];
      the wrapper gives every other SDRAM pin to the IP.

      In a flattened scope (what [Board_sim] builds) it is the native controller, since
      Cyclesim cannot run the IP. A design's simulation then runs against [Model]
      either way. *)
  module Intel : sig
    (** The Platform Designer system as the text of a [.qsys] file. [part] is the full
        ordering code, e.g., ["10M50DAF484C7G"]. *)
    val qsys : family:Family.t -> part:string -> clock_hz:int -> string

    (** Allows 10037, raised for constant conditions inside the generated controller, and
        171167, 176250 and 176251: the fitter keeps the IP's read register and its CKE and
        byte mask output registers out of the I/O cells, since each has logic beside it.
        The timing report still checks those pins. Combine it into the design's policy
        with [Sdram.message_policy]. *)
    val message_policy : Message_policy.t

    (** [family] and [device] are the board's, e.g., [Device.family] and [device] in a
        design. [device] is the full ordering code, which Platform Designer needs. *)
    val create
      :  family:Family.t
      -> device:string
      -> Scope.t
      -> Clock.t
      -> Signal.t Request.t
      -> dq:Signal.t I.t
      -> Signal.t Response.t * Signal.t O.t
  end

  (** The chip on the other side of the pins for [Board_sim]. *)
  module Model : sig
    type t

    (** [clock_hz] is the controller's clock, which the timing checks count in. A word
        never written reads as a value made from its address, so a read before any write
        returns a recognisable value, not 0. [chip] defaults to the [chip] the controller
        was made with. A test passes another to check that the model catches a timing the
        controller breaks. *)
    val create : ?chip:Chip.t -> clock_hz:int -> unit -> t

    (** The per-cycle function to pass to [Board_sim.Make(B).attach]:

        {[
          Sim.attach sim (fun o i -> Sdram.Model.model chip o.sdram i.sdram)
        ]}

        Raises on a command the chip's timing or state does not allow, on a pin pattern
        the controller never sends (e.g., BURST TERMINATE), on the FPGA driving the data
        pins in the cycle read data arrives, and on the first cycle a refresh is overdue,
        whether or not one comes later. A read's data is on the data pins for the one
        cycle the controller's input register takes it. Every other cycle the pins carry
        the complement of the last word driven, so a capture on the wrong cycle reads a
        wrong value. *)
    val model : t -> Bits.t ref O.t -> Bits.t ref I.t -> unit

    (** The number of each command received, by name, e.g., [("REFRESH", 3)]. *)
    val commands : t -> (string * int) list
  end
end
