(* io_standard.mli *)
open! Base

(** The electrical standard of a pin, as Quartus' IO_STANDARD assignment names it.

    Unlike [Family.t] this has an [Other] escape hatch. Quartus knows dozens of
    differential and memory-interface standards that we have no reason to list, and a
    board is entitled to use one. The named constructors cover what the DE-series boards
    actually assign, and [Other] carries anything else through unchanged. *)

type t =
  | Lvttl_3v3
  | Lvcmos_3v3
  | Schmitt_trigger_3v3
  (** An input buffer with hysteresis. The DE10-Lite uses this for its two pushbuttons,
          which are mechanical contacts and would otherwise bounce. *)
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

(** Every constructor except [Other]. *)
val all_known : t list

(** The exact string the IO_STANDARD assignment takes, e.g. "3.3-V LVTTL". *)
val to_qsf_string : t -> string

(** Never fails: anything we don't recognise becomes [Other], which turns back into the
    same string via [to_qsf_string]. Reading someone else's .qsf shouldn't blow up just
    because it uses a standard we haven't listed.

    The comparison ignores case, since vendor files aren't consistent about it. *)
val of_qsf_string : string -> t
