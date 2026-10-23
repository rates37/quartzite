open! Base
open Hardcaml
open Quartzite

(** The ADXL345 3-axis accelerometer on 4-wire SPI.

    [create] configures the chip, then reads all three axes each time the chip has a new
    sample. It configures the chip with four single-byte writes:

    + [DATA_FORMAT] (0x31): 4-wire SPI, interrupts active high, full resolution, right
      justified, and the range.
    + [BW_RATE] (0x2C): the data rate.
    + [INT_ENABLE] (0x2E): the DATA_READY interrupt on the INT1 pin.
    + [POWER_CTL] (0x2D): measurement mode.

    Then, each time INT1 rises, it reads [DATAX0] to [DATAZ1] (0x32 to 0x37) in one
    6-byte transaction.

    SCLK runs at 2 MHz or just under, within the chip's 5 MHz. CS stays high for at least
    200 ns between transactions.

    {2 Scale}

    Each axis is a signed 16-bit count, sign extended from the bits the range uses. In full
    resolution, one count is about 3.9 mg (1/256 g) at every range, and the range sets the
    number of bits:

    {v
      Range   Bits   Counts             1 g
      G2      10     -512 to 511        256
      G4      11     -1024 to 1023      256
      G8      12     -2048 to 2047      256
      G16     13     -4096 to 4095      256
    v}

    256 counts per g is the datasheet's typical sensitivity. Each part varies from it by a
    few percent.

    {2 Pins}

    The chip's SDI is the FPGA's output and SDO its input. Each pin changes at most once
    per half SCLK period (250 ns), so the pins get false paths, not delay budgets.
    SDO and INT1 pass through two registers each before use. *)

module Axes : sig
  type 'a t =
    { x : 'a [@bits 16]
    ; y : 'a [@bits 16]
    ; z : 'a [@bits 16]
    }
  [@@deriving sexp_of, hardcaml]
end

(** The full-scale range in g. *)
module Range : sig
  type t =
    | G2
    | G4
    | G8
    | G16
  [@@deriving sexp_of, compare, enumerate]

  (** The bits of each axis the range uses, from 10 at [G2] to 13 at [G16]. *)
  val significant_bits : t -> int
end

(** Samples per second. *)
module Data_rate : sig
  type t =
    | Hz_12_5
    | Hz_25
    | Hz_50
    | Hz_100
    | Hz_200
    | Hz_400
  [@@deriving sexp_of, compare, enumerate]
end

(** The register writes [create] makes, in order, as (address, value) pairs. *)
val init_writes : range:Range.t -> data_rate:Data_rate.t -> (int * int) list

module Make (_ : sig
    (** Every pin with ports named [g_sensor_cs_n], [g_sensor_sclk], [g_sensor_sdi],
        [g_sensor_sdo] and [g_sensor_int] (2 bits, INT1 at bit 0). *)
    val pins : Pin.t list
  end) : sig
  module I : sig
    type 'a t =
      { sdo : 'a
      ; int : 'a (** INT1 at bit 0, INT2 at bit 1. *)
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { cs_n : 'a
      ; sclk : 'a
      ; sdi : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val pin_groups : (string * Pin.t list) list

  (** False paths to and from every pin. *)
  val sdc_constraints : Sdc.t list

  (** Empty. *)
  val tristate_ports : Tristate_wrapper.Port.t list

  (** The driver in [domain]. [pins] is the board's peripheral input. [valid] is high
      for one cycle with each new sample. Defaults are [G2] and [Hz_100]. Raises if the
      domain's clock is under 16 MHz, too slow for SCLK's half period to leave room to
      read SDO. *)
  val create
    :  ?range:Range.t
    -> ?data_rate:Data_rate.t
    -> Domain.t
    -> pins:Signal.t I.t
    -> (Signal.t, Signal.t Axes.t) With_valid.t2 * Signal.t O.t

  (** The chip for simulations using [Board_sim]. *)
  module Model : sig
    (** The per-cycle function to pass to [Board_sim.Make(B).attach]. *)
    val model : Adxl345_model.t -> Bits.t ref O.t -> Bits.t ref I.t -> unit
  end
end
