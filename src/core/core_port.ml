open! Base
open Hardcaml

type declared =
  { name : string
  ; width : int
  ; output : Signal.t option
  }

let collecting : declared list ref list ref = ref []

let declare port =
  match !collecting with
  | [] ->
    raise_s
      [%message
        "A core port was declared outside a design's elaboration"
          ~name:(port.name : string)]
  | current :: _ ->
    if List.exists !current ~f:(fun other -> String.equal other.name port.name)
    then raise_s [%message "A core port was declared twice" ~name:(port.name : string)];
    current := port :: !current
;;

let output name signal =
  declare { name; width = Signal.width signal; output = Some signal }
;;

let input name width =
  declare { name; width; output = None };
  Signal.input name width
;;

let collect f =
  let current = ref [] in
  collecting := current :: !collecting;
  let finish () = collecting := List.tl_exn !collecting in
  match f () with
  | result ->
    finish ();
    result, List.rev !current
  | exception exn ->
    finish ();
    raise exn
;;
