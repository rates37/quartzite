(* quartus_message.ml *)
open! Core

type severity =
  | Info
  | Extra_info
  | Warning
  | Critical_warning
  | Error
[@@deriving sexp_of, compare, equal]

type t =
  { severity : severity
  ; code : int
  ; symbol : string
  ; tool : string
  ; text : string
  }
[@@deriving sexp_of, compare, equal]

let severity_of_string = function
  | "Info" -> Some Info
  | "Extra Info" -> Some Extra_info
  | "Warning" -> Some Warning
  | "Critical Warning" -> Some Critical_warning
  | "Error" -> Some Error
  | _ -> None
;;

let string_of_severity = function
  | Info -> "Info"
  | Extra_info -> "Extra Info"
  | Warning -> "Warning"
  | Critical_warning -> "Critical Warning"
  | Error -> "Error"
;;

let to_string_hum t =
  Printf.sprintf "%s (%d): %s [%s]" (string_of_severity t.severity) t.code t.text t.tool
;;

(* A .qmsg is a sequence of brace-nested groups holding quoted strings, bare words and
   numbers. E.g.:

     { "Warning" "WMLS_MLS_STUCK_PIN_HDR" "" "Output pins are stuck at VCC or GND"
       { <sub-messages> } { <source locations> } 0 13024 "<format>" 0 0 "Fitter" 0 -1
       1788696627662 ""}

   Nothing names the fields, so parse the structure generically and pick fields out by
   position afterwards. *)
module Node = struct
  type t =
    | String of string
    | Atom of string
    | Group of t list
end

exception Parse_error of string * int

let is_delimiter c = Char.is_whitespace c || Char.equal c '{' || Char.equal c '}'

(* Quartus escapes with a backslash, both for quotes inside a string and for the brackets
   of a bus index ("hex0\[7\]"). Next character is literal. *)
let parse_string text start =
  let length = String.length text in
  let buffer = Buffer.create 64 in
  let rec go i =
    if i >= length then raise (Parse_error ("unterminated string", start));
    match text.[i] with
    | '\\' when i + 1 < length ->
      Buffer.add_char buffer text.[i + 1];
      go (i + 2)
    | '"' -> Buffer.contents buffer, i + 1
    | c ->
      Buffer.add_char buffer c;
      go (i + 1)
  in
  go (start + 1)
;;

let rec parse_node text i =
  match text.[i] with
  | '"' ->
    let string, i = parse_string text i in
    Node.String string, i
  | '{' ->
    let items, i = parse_group text (i + 1) in
    Node.Group items, i
  | '}' -> raise (Parse_error ("unexpected }", i))
  | _ ->
    let stop =
      match
        String.lfindi text ~pos:i ~f:(fun _ c -> is_delimiter c || Char.equal c '"')
      with
      | Some stop -> stop
      | None -> String.length text
    in
    Node.Atom (String.sub text ~pos:i ~len:(stop - i)), stop

and parse_group text i =
  let length = String.length text in
  let rec go i acc =
    let i = ref i in
    while !i < length && Char.is_whitespace text.[!i] do
      Int.incr i
    done;
    if !i >= length
    then raise (Parse_error ("unterminated group", !i))
    else if Char.equal text.[!i] '}'
    then List.rev acc, !i + 1
    else (
      let node, next = parse_node text !i in
      go next (node :: acc))
  in
  go i []
;;

let parse_records text =
  let length = String.length text in
  let rec go i acc =
    let i = ref i in
    while !i < length && Char.is_whitespace text.[!i] do
      Int.incr i
    done;
    if !i >= length
    then List.rev acc
    else if Char.equal text.[!i] '{'
    then (
      let items, next = parse_group text (!i + 1) in
      go next (items :: acc))
    else raise (Parse_error ("expected a record starting with {", !i))
  in
  go 0 []
;;

(* Fields by position: severity, symbol, the substituted arguments, the text, the
   sub-messages, the source locations, an unused count, the code, the format string, two
   unused counts, then the tool. Everything after that is a timestamp and internal
   bookkeeping. *)
let rec of_record record ~within =
  let bad what =
    Or_error.error_s
      [%message
        "Unrecognised record in a Quartus message file"
          ~file:(within : string)
          ~problem:(what : string)
          ~hint:
            "the .qmsg format is undocumented and may differ in another Quartus version"]
  in
  match record with
  | Node.String severity
    :: Node.String symbol
    :: Node.String _arguments
    :: Node.String text
    :: Node.Group sub_messages
    :: _locations
    :: Node.Atom _
    :: Node.Atom code
    :: Node.String _format
    :: Node.Atom _
    :: Node.Atom _
    :: Node.String tool
    :: _ ->
    (match severity_of_string severity, Int.of_string_opt code with
     | None, _ -> bad ("unknown severity " ^ severity)
     | _, None -> bad ("code is not a number: " ^ code)
     | Some severity, Some code ->
       let open Or_error.Let_syntax in
       let%map sub_messages =
         List.map sub_messages ~f:(function
           | Node.Group record -> of_record record ~within
           | _ -> bad "a sub-message that is not a record")
         |> Or_error.all
       in
       { severity; code; symbol; tool; text } :: List.concat sub_messages)
  | _ -> bad "wrong number or type of fields"
;;

let of_string text ~within =
  match parse_records text with
  | exception Parse_error (what, position) ->
    Or_error.error_s
      [%message
        "Cannot parse a Quartus message file"
          ~file:(within : string)
          ~problem:(what : string)
          ~at_character:(position : int)]
  | records ->
    List.map records ~f:(of_record ~within) |> Or_error.all |> Or_error.map ~f:List.concat
;;

let of_qmsg_file file =
  match In_channel.read_all file with
  | exception exn ->
    Or_error.error_s
      [%message
        "Cannot read a Quartus message file" ~file ~_:(Exn.to_string exn : string)]
  | text -> of_string text ~within:file
;;

let of_db_dir ?project dir =
  match Stdlib.Sys.readdir dir with
  | exception exn ->
    Or_error.error_s
      [%message
        "Cannot read the Quartus db directory"
          ~dir
          ~_:(Exn.to_string exn : string)
          ~hint:"messages live in the project's db/, not in output_files/"]
  | entries ->
    Array.to_list entries
    |> List.filter ~f:(fun entry ->
      String.is_suffix entry ~suffix:".qmsg"
      &&
      match project with
      | None -> true
      | Some project -> String.is_prefix entry ~prefix:(project ^ "."))
    |> List.sort ~compare:String.compare
    |> List.map ~f:(fun entry -> of_qmsg_file (Stdlib.Filename.concat dir entry))
    |> Or_error.all
    |> Or_error.map ~f:List.concat
;;

let always_allowed_codes =
  [ 18236 (* NUM_PARALLEL_PROCESSORS is not set in the .qsf. *)
  ; 292013 (* LogicLock is a licensed feature and this is Quartus Prime Lite. *)
  ]
;;
