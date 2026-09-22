open! Base

type t =
  | Lvttl_3v3
  | Lvcmos_3v3
  | Schmitt_trigger_3v3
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

val all_known : t list
val to_qsf_string : t -> string
val of_qsf_string : string -> t
