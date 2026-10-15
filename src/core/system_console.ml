open! Core

let begin_marker = "@@QZ-BEGIN "
let end_marker = "@@QZ-END"

let wrap command =
  sprintf
    "set __qz_status [catch {%s} __qz_result]; puts \"%s$__qz_status\"; puts \
     $__qz_result; puts \"%s\"\n"
    command
    begin_marker
    end_marker
;;

(* Windows tools end lines with CRLF. *)
let strip_cr line = String.chop_suffix line ~suffix:"\r" |> Option.value ~default:line

let read_reply ~next_line ~on_other_line =
  (* system-console prints its "% " prompt without a newline so the prompt and the
     opening sentinel can share a line. *)
  let rec find_begin () =
    match next_line () with
    | None -> Or_error.error_string "system-console exited before replying"
    | Some line ->
      let line = strip_cr line in
      (match String.substr_index line ~pattern:begin_marker with
       | Some i ->
         let status = String.drop_prefix line (i + String.length begin_marker) in
         Ok (String.strip status)
       | None ->
         on_other_line line;
         find_begin ())
  in
  let rec body lines =
    match next_line () with
    | None -> Or_error.error_string "system-console exited in the middle of a reply"
    | Some line ->
      let line = strip_cr line in
      if String.equal line end_marker
      then Ok (String.concat ~sep:"\n" (List.rev lines))
      else body (line :: lines)
  in
  let open Or_error.Let_syntax in
  let%bind status = find_begin () in
  let%bind result = body [] in
  match status with
  | "0" -> Ok result
  | status ->
    Or_error.error_s
      [%message "system-console command failed" (status : string) (result : string)]
;;

type t =
  { input : In_channel.t
  ; output : Out_channel.t
  ; on_output : string -> unit
  ; mutable closed : bool
  }

let eval t command =
  if t.closed
  then Or_error.error_string "This system-console session is closed"
  else (
    Out_channel.output_string t.output (wrap command);
    Out_channel.flush t.output;
    read_reply
      ~next_line:(fun () -> In_channel.input_line t.input)
      ~on_other_line:t.on_output)
;;

let close t =
  if not t.closed
  then (
    t.closed <- true;
    (* system-console ends when its stdin closes. *)
    (try Out_channel.close t.output with
     | _ -> ());
    match Core_unix.close_process (t.input, t.output) with
    | (_ : Core_unix.Exit_or_signal.t) -> ()
    | exception _ -> ())
;;

let start ?(on_output = ignore) toolchain =
  match Toolchain.bin toolchain "system-console" with
  | exception exn -> Or_error.of_exn exn
  | executable ->
    let command =
      List.map [ executable; "-cli"; "-disable_readline" ] ~f:Filename.quote
      |> String.concat ~sep:" "
    in
    let input, output = Core_unix.open_process (command ^ " 2>&1") in
    let t = { input; output; on_output; closed = false } in
    (match eval t "set __qz_ready 1" with
     | Ok (_ : string) -> Ok t
     | Error error ->
       close t;
       Error (Error.tag error ~tag:"system-console did not start"))
;;

(* A TCL list. An item containing spaces is braced. *)
let parse_list s =
  let rec go chars current acc ~depth =
    match chars with
    | [] ->
      let acc =
        if List.is_empty current then acc else String.of_list (List.rev current) :: acc
      in
      List.rev acc
    | '{' :: rest when depth = 0 -> go rest current acc ~depth:1
    | '}' :: rest when depth = 1 -> go rest current acc ~depth:0
    | (' ' | '\n' | '\t') :: rest when depth = 0 ->
      let acc =
        if List.is_empty current then acc else String.of_list (List.rev current) :: acc
      in
      go rest [] acc ~depth
    | c :: rest -> go rest (c :: current) acc ~depth
  in
  go (String.to_list s) [] [] ~depth:0
;;

let brace s = "{" ^ s ^ "}"
