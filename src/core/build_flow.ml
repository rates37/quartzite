open! Core

let die error =
  eprintf "%s\n%!" (Error.to_string_hum error);
  Stdlib.exit 1
;;

let ok_or_die = function
  | Ok value -> value
  | Error error -> die error
;;

let or_die_on_raise f =
  match f () with
  | () -> ()
  | exception exn -> die (Error.of_exn exn)
;;

let find_toolchain ?hint () = ok_or_die (Toolchain.find ?hint ())
let sof ~dir ~project = dir ^/ "output_files" ^/ project ^ ".sof"
let for_printing policy = Option.value policy ~default:Message_policy.empty

let print_report report ~policy ~what =
  printf "%s\n%s%!" what (Report.to_string_hum ~policy:(for_printing policy) report)
;;

let assert_allowed report ~policy =
  Option.iter policy ~f:(fun policy ->
    or_die_on_raise (fun () -> Report.assert_no_unexpected_messages report ~policy))
;;

let stage_name : Toolchain.Stage.t -> string = function
  | Synthesis -> "synthesis"
  | Fit -> "the fitter"
  | Assembler -> "the assembler"
  | Timing -> "timing analysis"
;;

let first_stage ~force toolchain ~dir ~project : Toolchain.Stage.t option =
  if force
  then Some Synthesis
  else (
    match Toolchain.first_stale toolchain ~dir ~project with
    | Ok None ->
      printf "skipped every stage, which Quartus reports current\n%!";
      None
    | Ok (Some Synthesis) -> Some Synthesis
    | Ok (Some stage) ->
      let skipped =
        List.take_while Toolchain.Stage.all ~f:(fun earlier ->
          not (Toolchain.Stage.equal earlier stage))
      in
      printf
        "skipped %s, which Quartus reports current. Running from %s\n%!"
        (String.concat ~sep:" and " (List.map skipped ~f:stage_name))
        (stage_name stage);
      Some stage
    | Error error ->
      printf
        "running every stage: %s\n%!"
        (Error.to_string_hum (Error.tag error ~tag:"cannot tell which stages are stale"));
      Some Synthesis)
;;

let compile ?(force = false) toolchain ~dir ~project ~policy =
  let from = first_stage ~force toolchain ~dir ~project in
  let report = ok_or_die (Toolchain.compile_from toolchain ~dir ~project ~from) in
  print_report report ~policy ~what:"compiled";
  assert_allowed report ~policy;
  report
;;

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
