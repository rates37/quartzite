open! Base

(** A model of the ADXL345 accelerometer, for simulation only.

    It holds the register file, decodes SPI mode 3 one clock cycle at a time, and makes
    samples at the rate in [BW_RATE] once [POWER_CTL] asks for measurement. Until then the
    data registers read 0 and no sample is ready.

    It raises when the pins do what the chip does not allow: CS falling or rising with
    SCLK low, CS and SCLK changing in the same cycle, SCLK faster than 5 MHz, CS high for
    less than 150 ns between transactions, a transaction ending part way through a byte, a
    write to a read-only register, or more than one data byte without the multi-byte bit.

    [Adxl345.Make(...).Model] connects it to [Board_sim]. *)

type t

(** [clock_hz] is the clock the pins change on. *)
val create : clock_hz:int -> unit -> t

(** The acceleration on each axis, in g, from the next sample onwards. 0 until set. *)
val set_acceleration : t -> x:float -> y:float -> z:float -> unit

(** One cycle of the pins. *)
val step : t -> cs_n:bool -> sclk:bool -> sdi:bool -> unit

(** The pins the chip drives, after the last [step]. [sdo] is low when the chip does not
    drive it. *)
val sdo : t -> bool

val int1 : t -> bool
val int2 : t -> bool

module Transaction : sig
  type t =
    | Write of
        { address : int
        ; data : int list
        }
    | Read of
        { address : int
        ; data : int list
        }
  [@@deriving sexp_of]
end

(** Every transaction so far, oldest first. *)
val transactions : t -> Transaction.t list

(** A register's value. *)
val register : t -> int -> int

(** The number of samples made so far. *)
val samples : t -> int
