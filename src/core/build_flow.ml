(* build_flow.ml *)
open! Core

let die error =
  eprintf "%s\n%!" (Error.to_string_hum error);
  Stdlib.exit 1
;;

let ok_or_die = function
  | Ok value -> value
  | Error error -> die error
;;

(* The allowlist rule raises rather than returning an error, so that a test can assert on
   the exception. A front end wants it as an exit instead. *)
let or_die_on_raise f =
  match f () with
  | () -> ()
  | exception exn -> die (Error.of_exn exn)
;;

let find_toolchain ?hint () = ok_or_die (Toolchain.find ?hint ())
let sof ~dir ~project = dir ^/ "output_files" ^/ project ^ ".sof"

let assert_allowed report ~allowed =
  Option.iter allowed ~f:(fun allowed ->
    or_die_on_raise (fun () -> Report.assert_no_unexpected_messages report ~allowed))
;;

let compile toolchain ~dir ~project ~allowed =
  let report = ok_or_die (Toolchain.compile toolchain ~dir ~project) in
  printf "compiled\n%s%!" (Report.to_string_hum report);
  assert_allowed report ~allowed;
  report
;;

let synthesize toolchain ~dir ~project ~allowed =
  let messages = ok_or_die (Toolchain.synthesize toolchain ~dir ~project) in
  let warnings =
    List.filter messages ~f:(fun (message : Quartus_message.t) ->
      Quartus_message.compare_severity message.severity Warning >= 0)
  in
  List.iter warnings ~f:(fun message ->
    print_endline (Quartus_message.to_string_hum message));
  printf "analysis and synthesis passed, %d warnings\n%!" (List.length warnings);
  Option.iter allowed ~f:(fun allowed ->
    or_die_on_raise (fun () -> Report.assert_messages_allowed warnings ~allowed));
  messages
;;

let program toolchain ~sof ?cable ?device_index () =
  ok_or_die (Toolchain.program toolchain ~sof ?cable ?device_index ());
  printf "programmed %s\n%!" sof
;;

let flash toolchain ~sof ~configuration_image ~device ?cable ?device_index () =
  let image =
    ok_or_die
      (Toolchain.to_configuration_image toolchain ~sof ~configuration_image ~device)
  in
  ok_or_die (Toolchain.program_flash toolchain ~image ?cable ?device_index ());
  printf "flashed %s\n%!" image
;;
