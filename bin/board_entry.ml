(* board_entry.ml *)
open! Core
open Quartzite

type t =
  { id : string
  ; library : string
  ; module_path : string
  ; board : (module Board_intf.S)
  }

let find entries name =
  match List.find entries ~f:(fun entry -> String.equal entry.id name) with
  | Some entry -> Ok entry
  | None ->
    Or_error.error_s
      [%message
        "No such board"
          ~_:(name : string)
          ~boards:(List.map entries ~f:(fun entry -> entry.id) : string list)
          ~hint:"quartzite boards lists them"]
;;

let with_ordering_code entries device =
  List.filter entries ~f:(fun entry ->
    let module B = (val entry.board) in
    String.Caseless.equal B.device device)
;;

let with_jtag_device entries device =
  List.filter entries ~f:(fun entry ->
    let module B = (val entry.board) in
    String.Caseless.is_prefix device ~prefix:B.Device.part)
;;
