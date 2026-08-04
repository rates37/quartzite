(* io_standard.ml *)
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

let all_known =
  [ Lvttl_3v3
  ; Lvcmos_3v3
  ; Schmitt_trigger_3v3
  ; Lvttl_3v0
  ; Lvcmos_3v0
  ; Volts_2v5
  ; Volts_1v8
  ; Volts_1v5
  ; Volts_1v2
  ; Lvds
  ; Sstl_2_class_i
  ; Sstl_18_class_i
  ]
;;

let to_qsf_string = function
  | Lvttl_3v3 -> "3.3-V LVTTL"
  | Lvcmos_3v3 -> "3.3-V LVCMOS"
  | Schmitt_trigger_3v3 -> "3.3 V SCHMITT TRIGGER"
  | Lvttl_3v0 -> "3.0-V LVTTL"
  | Lvcmos_3v0 -> "3.0-V LVCMOS"
  | Volts_2v5 -> "2.5 V"
  | Volts_1v8 -> "1.8 V"
  | Volts_1v5 -> "1.5 V"
  | Volts_1v2 -> "1.2 V"
  | Lvds -> "LVDS"
  | Sstl_2_class_i -> "SSTL-2 Class I"
  | Sstl_18_class_i -> "SSTL-18 Class I"
  | Other other -> other
;;

let of_qsf_string string =
  match
    List.find all_known ~f:(fun t ->
      String.Caseless.equal (to_qsf_string t) (String.strip string))
  with
  | Some t -> t
  | None -> Other string
;;
