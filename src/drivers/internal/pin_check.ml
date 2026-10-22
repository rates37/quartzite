(* The check every driver makes of the pin table a board gives it: each port has one pin
   per bit, and each pin is on a port. A driver runs it when its functor is applied, so a
   wrong pin table fails as soon as the board is linked. *)

open! Base
open Quartzite

(* [ports] with each tristate port's input, output and output enable replaced by its pad,
   which is the port name the pins carry. *)
let pads ~ports ~(tristates : Tristate_wrapper.Port.t list) =
  let joined port =
    List.exists tristates ~f:(fun tristate ->
      List.mem
        [ tristate.input; tristate.output; tristate.output_enable ]
        port
        ~equal:String.equal)
  in
  List.filter ports ~f:(fun (port, _) -> not (joined port))
  @ List.map tristates ~f:(fun tristate -> tristate.pad, tristate.width)
;;

(* [ports] are the pad names and widths, as [pads] returns them. [driver] names the driver
   in the message. *)
let check ~driver ~ports ~(pins : Pin.t list) =
  List.iter ports ~f:(fun (port, width) ->
    let pins = List.count pins ~f:(fun (pin : Pin.t) -> String.equal pin.port port) in
    if pins <> width
    then
      raise_s
        [%message
          "A driver's pins do not match its ports"
            (driver : string)
            (port : string)
            (width : int)
            (pins : int)
            ~hint:"the pin table needs one pin per bit of each port"]);
  List.iter pins ~f:(fun (pin : Pin.t) ->
    if not (List.Assoc.mem ports pin.port ~equal:String.equal)
    then
      raise_s
        [%message
          "A driver's pin is on none of its ports"
            (driver : string)
            (pin : Pin.t)
            ~ports:(List.map ports ~f:fst : string list)])
;;
