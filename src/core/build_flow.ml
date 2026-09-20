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

(* [policy] of [None] prints the messages as a policy with no rules would and checks
   nothing, which is what a front end whose policy flag was not given passes. *)
let for_printing policy = Option.value policy ~default:Message_policy.empty

let print_report report ~policy ~what =
  printf "%s\n%s%!" what (Report.to_string_hum ~policy:(for_printing policy) report)
;;

let assert_allowed report ~policy =
  Option.iter policy ~f:(fun policy ->
    or_die_on_raise (fun () -> Report.assert_no_unexpected_messages report ~policy))
;;

let compile toolchain ~dir ~project ~policy =
  let report = ok_or_die (Toolchain.compile toolchain ~dir ~project) in
  print_report report ~policy ~what:"compiled";
  assert_allowed report ~policy;
  report
;;

(* A stage that returns messages rather than a report is reported the same way whichever
   stage it was: print what the policy says to print, say how much, then apply it. *)
let stage toolchain ~what ~run ~policy =
  let messages = ok_or_die (run toolchain) in
  let printed = Message_policy.describe_all (for_printing policy) messages in
  List.iter printed ~f:print_endline;
  printf "%s, %d messages\n%!" what (List.length printed);
  Option.iter policy ~f:(fun policy ->
    or_die_on_raise (fun () -> Report.assert_messages_allowed messages ~policy));
  messages
;;

let synthesize toolchain ~dir ~project ~policy =
  stage
    toolchain
    ~what:"analysis and synthesis passed"
    ~run:(fun toolchain -> Toolchain.synthesize toolchain ~dir ~project)
    ~policy
;;

let fit toolchain ~dir ~project ~policy =
  stage
    toolchain
    ~what:"fitted"
    ~run:(fun toolchain -> Toolchain.fit toolchain ~dir ~project)
    ~policy
;;

let assemble toolchain ~dir ~project ~policy =
  stage
    toolchain
    ~what:"assembled"
    ~run:(fun toolchain -> Toolchain.assemble toolchain ~dir ~project)
    ~policy
;;

let sta toolchain ~dir ~project ~policy =
  let report = ok_or_die (Toolchain.sta toolchain ~dir ~project) in
  print_report report ~policy ~what:"timing analysed";
  assert_allowed report ~policy;
  report
;;

let early_timing_estimate toolchain ~dir ~project ~policy =
  let report = ok_or_die (Toolchain.early_timing_estimate toolchain ~dir ~project) in
  print_report report ~policy ~what:"estimated";
  assert_allowed report ~policy;
  report
;;

let program toolchain ~sof ?cable ?device_index ?jtag_idcode () =
  ok_or_die (Toolchain.program toolchain ~sof ?cable ?device_index ?jtag_idcode ());
  printf "programmed %s\n%!" sof
;;

let flash toolchain ~sof ~configuration_image ~device ?cable ?device_index ?jtag_idcode ()
  =
  let image =
    ok_or_die
      (Toolchain.to_configuration_image toolchain ~sof ~configuration_image ~device)
  in
  ok_or_die
    (Toolchain.program_flash toolchain ~image ?cable ?device_index ?jtag_idcode ());
  printf "flashed %s\n%!" image
;;
