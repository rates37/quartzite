(* family.ml *)
open! Base

(* TODO: only Max_10 and Cyclone_iv_e are used and verified so far, and only their two
   simulation libraries have been loaded by vsim. See the note in the .mli. *)

type t =
  | Max_10
  | Cyclone_iv_e
  | Cyclone_iv_gx
  | Cyclone_10_lp
  | Cyclone_v
[@@deriving sexp_of, compare, equal, enumerate]

let to_string = function
  | Max_10 -> "MAX 10"
  | Cyclone_iv_e -> "Cyclone IV E"
  | Cyclone_iv_gx -> "Cyclone IV GX"
  | Cyclone_10_lp -> "Cyclone 10 LP"
  | Cyclone_v -> "Cyclone V"
;;

let simulation_library = function
  | Max_10 -> "fiftyfivenm_ver"
  | Cyclone_iv_e -> "cycloneive_ver"
  | Cyclone_iv_gx -> "cycloneiv_ver"
  | Cyclone_10_lp -> "cyclone10lp_ver"
  | Cyclone_v -> "cyclonev_ver"
;;

let of_string string =
  match List.find all ~f:(fun t -> String.equal (to_string t) string) with
  | Some t -> Ok t
  | None ->
    Or_error.error_s
      [%message
        "Unrecognised device family"
          ~_:(string : string)
          ~known:(List.map all ~f:to_string : string list)]
;;
