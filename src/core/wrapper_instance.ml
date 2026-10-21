open! Base

type connection =
  | Pins_output of string
  | Pins_inout of string
  | Core of string
[@@deriving sexp_of, equal]

type t =
  { module_name : string
  ; instance_name : string
  ; ports : (string * connection) list
  }
[@@deriving sexp_of, equal]

let pin_ports t =
  List.filter_map t.ports ~f:(fun (_, connection) ->
    match connection with
    | Pins_output port | Pins_inout port -> Some port
    | Core _ -> None)
;;
