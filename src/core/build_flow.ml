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

(* A stage that returns messages rather than a report is reported the same way whichever
   stage it was: print what it complained about, say how much, then apply the allowlist. *)
let stage toolchain ~what ~run ~allowed =
  let messages = ok_or_die (run toolchain) in
  let warnings =
    List.filter messages ~f:(fun (message : Quartus_message.t) ->
      Quartus_message.compare_severity message.severity Warning >= 0)
  in
  List.iter warnings ~f:(fun message ->
    print_endline (Quartus_message.to_string_hum message));
  printf "%s, %d warnings\n%!" what (List.length warnings);
  Option.iter allowed ~f:(fun allowed ->
    or_die_on_raise (fun () -> Report.assert_messages_allowed warnings ~allowed));
  messages
;;

let synthesize toolchain ~dir ~project ~allowed =
  stage
    toolchain
    ~what:"analysis and synthesis passed"
    ~run:(fun toolchain -> Toolchain.synthesize toolchain ~dir ~project)
    ~allowed
;;

let fit toolchain ~dir ~project ~allowed =
  stage
    toolchain
    ~what:"fitted"
    ~run:(fun toolchain -> Toolchain.fit toolchain ~dir ~project)
    ~allowed
;;

let assemble toolchain ~dir ~project ~allowed =
  stage
    toolchain
    ~what:"assembled"
    ~run:(fun toolchain -> Toolchain.assemble toolchain ~dir ~project)
    ~allowed
;;

let sta toolchain ~dir ~project ~allowed =
  let report = ok_or_die (Toolchain.sta toolchain ~dir ~project) in
  printf "timing analysed\n%s%!" (Report.to_string_hum report);
  assert_allowed report ~allowed;
  report
;;

let early_timing_estimate toolchain ~dir ~project ~allowed =
  let report = ok_or_die (Toolchain.early_timing_estimate toolchain ~dir ~project) in
  printf "estimated\n%s%!" (Report.to_string_hum report);
  assert_allowed report ~allowed;
  report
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
