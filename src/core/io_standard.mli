open! Base

(** The electrical standard of a pin spelled in the way the Quartus IO_STANDARD
    assignment uses.

    The named constructors cover the standards the DE-series boards assign. Quartus
    supports many more, mostly differential and memory-interface standards. A board that
    needs one of those can use [Other], which passes the string through unchanged. *)

type t =
  | Lvttl_3v3
  | Lvcmos_3v3
  | Schmitt_trigger_3v3
  (** An input buffer with hysteresis. The DE10-Lite puts its two pushbuttons on this
      standard to reduce contact bounce. *)
  | Lvttl_3v0
  | Lvcmos_3v0
  | Volts_2v5
  | Volts_1v8
  | Volts_1v5
  | Volts_1v2
  | Lvds
  | Sstl_2_class_i
  | Sstl_18_class_i
  | Other of string
[@@deriving sexp_of, compare, equal]

(** All the known constructors (all except the [Other]s. *)
val all_known : t list

(** The value of the IO_STANDARD assignment, e.g. ["3.3-V LVTTL"]. *)
val to_qsf_string : t -> string

(** Reads an IO_STANDARD value from a .qsf fiel. Matching ignores case and surrounding
    whitespace, since vendor files are typically inconsistent about both. An
    unrecognised string is treated as [Other], so reading a .qsf never fails on a
    standard that might be missing from this list. *)
val of_qsf_string : string -> t
