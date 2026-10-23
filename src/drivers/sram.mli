open! Base
open Hardcaml
open Quartzite

(** Asynchronous SRAM with a 16-bit data bus: a controller in Hardcaml and a model of the
    chip for simulation.

    The chip has no clock, so the controller runs on the design's own clock and each access
    takes a fixed number of its cycles. It serves one access at a time. Each access starts
    with a cycle where neither side drives the data pins, so the chip and the FPGA never
    drive them at once:

    - a read sets the address, then takes OE low for [read_cycles] cycles and captures the
      data at the end of the last;
    - a write sets the address, then drives the data with WE low for [write_cycles] cycles,
      then holds the data one more cycle with WE high.

    The cycle counts come from the chip's timing and the clock's frequency. At 50 MHz with
    the DE2-115's chip, the controller takes a request every 4 cycles, about 25 MB/s.

    The request and response match [Sdram]'s, so a design moves between the two with the
    module name and the widths changed.

    {2 Timing constraints}

    No clock leaves the FPGA, so [create] bounds each pin path with [Sdc.Max_delay] and
    [Sdc.Min_delay]: from the controller's registers to the pins, and from the data pins
    back to the capture register. The budgets leave the chip's access and pulse times
    inside the cycles the controller allows. Each register on a pin is placed in the pin's
    I/O cell. *)

(** A chip's timing in nanoseconds, from its datasheet. *)
module Chip : sig
  type t =
    { t_aa : float (** Address to data out *)
    ; t_doe : float (** OE low to data out *)
    ; t_ba : float (** UB or LB low to data out *)
    ; t_oha : float (** Data out held after the address changes *)
    ; t_hzoe : float (** OE high to the data pins released *)
    ; t_pwe : float (** WE pulse width with OE high *)
    ; t_aw : float (** Address setup to the end of a write *)
    ; t_sd : float (** Data setup to the end of a write *)
    ; t_hd : float (** Data hold after the end of a write *)
    }
  [@@deriving sexp_of]

  (** The ISSI IS61WV102416BLL in its -10 grade, as on the DE2-115, from the datasheet
      (rev. G, read and write cycle switching characteristics). *)
  val is61wv102416bll_10 : t
end

module Make (_ : sig
    (** 20 on the DE2-115: 1M 16-bit words. *)
    val address_bits : int

    val chip : Chip.t

    (** Every pin, with ports named [sram_addr], [sram_dq], [sram_ce_n], [sram_oe_n],
        [sram_we_n], [sram_ub_n] and [sram_lb_n]. *)
    val pins : Pin.t list
  end) : sig
  (** 16. *)
  val data_bits : int

  val capacity_bytes : int

  (** Taken when [valid] and [Response.ready] are both high. [address] is a
      word address, and [byteenable] bit 0 is the low byte. *)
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

  module Response : sig
    type 'a t =
      { readdata : 'a
      ; readdatavalid : 'a
      ; ready : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** The data pins as the design reads them, [sram_dq_i]. *)
  module I : sig
    type 'a t = { dq : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { addr : 'a
      ; dq : 'a (** [sram_dq_o] *)
      ; dq_oe : 'a (** [sram_dq_oe], one bit per data pin *)
      ; ce_n : 'a
      ; oe_n : 'a
      ; we_n : 'a
      ; ub_n : 'a
      ; lb_n : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val pin_groups : (string * Pin.t list) list

  (** Empty. [create] contributes the constraints since the budgets depend on the clock. *)
  val sdc_constraints : Sdc.t list

  (** [sram_dq], joined from [I.dq], [O.dq] and [O.dq_oe]. *)
  val tristate_ports : Tristate_wrapper.Port.t list

  (** The cycles a read holds OE low, and a write WE low, at [clock_hz]. *)
  val read_cycles : clock_hz:int -> int

  val write_cycles : clock_hz:int -> int

  (** The controller in [domain]. [dq] is the data pins' input, from the board's
      peripheral inputs. Raises if the request has the wrong widths or if the clock's
      period is shorter than the 12 ns I/O budgets, i.e. faster than about 83 MHz. *)
  val create
    :  Domain.t
    -> Signal.t Request.t
    -> dq:Signal.t I.t
    -> Signal.t Response.t * Signal.t O.t

  (** The chip, for simulations using [Board_sim]. *)
  module Model : sig
    type t

    (** [clock_hz] is the controller's clock. [chip] defaults to the [chip] the
        controller was made with. A test passes another to check that the model catches
        a timing the controller breaks. *)
    val create : ?chip:Chip.t -> clock_hz:int -> unit -> t

    (** The per-cycle function to pass to [Board_sim.Make(B).attach]. Raises if:
        - the chip and the FPGA drive the data pins at once;
        - the FPGA drives the data pins within [t_hzoe] of OE rising;
        - WE is low for less than [t_pwe];
        - the address or data change while WE is low;
        - the address is set up for less than [t_aw] or the data for less than [t_sd],
          before WE rises.

        While OE is low it drives the
        word at the address once the address has been steady for [t_aa] and OE low for
        [t_doe]. Before then it drives a placeholder value derived from the address.
        While the chip drives nothing, the pins carry the complement of the last word
        driven, so a capture after OE rises reads a wrong value. *)
    val model : t -> Bits.t ref O.t -> Bits.t ref I.t -> unit

    (** The number of reads and writes completed. A read counts once, on the first
        cycle its word is on the pins. *)
    val reads : t -> int

    val writes : t -> int
  end
end
