(* test_constraints.ml *)
open! Core
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite

let lines_matching text ~substring =
  String.split_lines text
  |> List.count ~f:(fun line -> String.is_substring line ~substring)
;;

(* Written over [Board_intf.S] rather than one board, so a board added later gets all of
   these checks just by calling this with its own module. *)
let check_board (module B : Board_intf.S) =
  let module C = Constraints.Make (B) in
  let qsf = C.qsf ~project:"p" ~top:"t" in
  let locations = lines_matching qsf ~substring:"set_location_assignment" in
  let standards = lines_matching qsf ~substring:"-name IO_STANDARD" in
  printf "%s\n" B.name;
  printf "  locations=%d standards=%d\n" locations standards;
  if locations <> standards
  then
    print_s
      [%message
        "A pin was assigned a location without an I/O standard. This is the \
         bank-conflict bug: unassigned pins default to 2.5 V, not to the project's 3.3 \
         V."
          ~(locations : int)
          ~(standards : int)];
  if locations <> List.length B.Pins.all
  then
    print_s
      [%message
        "Not every pin reached the .qsf"
          ~emitted:(locations : int)
          ~declared:(List.length B.Pins.all : int)];
  (* The backstop globals. They don't replace the per-pin standards checked above, they
     just cover pins the design never mentions. *)
  List.iter
    [ "STRATIX_DEVICE_IO_STANDARD"; "RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP" ]
    ~f:(fun assignment ->
      if lines_matching qsf ~substring:assignment <> 1
      then print_s [%message "Missing or duplicated global" ~_:(assignment : string)]);
  (* Every clock the board declares needs a constraint. Without one Quartus makes up a
     default and then reports timing closure that doesn't mean anything. *)
  let sdc = C.sdc () in
  List.iter B.clocks ~f:(fun clock ->
    if
      not (String.is_substring sdc ~substring:(Printf.sprintf "get_ports %s]" clock.port))
    then print_s [%message "Clock is not constrained in the .sdc" ~_:(clock : Clock.t)])
;;

let%expect_test "every assigned pin has an explicit IO_STANDARD" =
  check_board (module De10_lite);
  [%expect
    {|
    DE10-Lite
      locations=73 standards=73
    |}]
;;

let%expect_test "a pin cannot reach the .qsf without its I/O standard" =
  (* Negative control for the check above. [Pin.to_qsf_lines] is what makes the counts
     match in the first place, so the guard is only worth anything if it would actually
     notice them not matching. *)
  let qsf =
    let module C = Constraints.Make (De10_lite) in
    C.qsf ~project:"p" ~top:"t"
  in
  let sabotaged =
    String.split_lines qsf
    |> List.filter ~f:(fun line ->
      not (String.is_substring line ~substring:{|IO_STANDARD "3.3 V SCHMITT TRIGGER"|}))
    |> String.concat_lines
  in
  printf
    "locations=%d standards=%d\n"
    (lines_matching sabotaged ~substring:"set_location_assignment")
    (lines_matching sabotaged ~substring:"-name IO_STANDARD");
  [%expect {| locations=73 standards=71 |}]
;;

let%expect_test "identity comes from the board, not from a literal" =
  let module C = Constraints.Make (De10_lite) in
  let qsf = C.qsf ~project:"my_project" ~top:"my_top" in
  String.split_lines qsf
  |> List.filter ~f:(fun line ->
    List.exists [ "FAMILY"; "DEVICE"; "TOP_LEVEL_ENTITY"; "SDC_FILE" ] ~f:(fun name ->
      String.is_substring line ~substring:("-name " ^ name)))
  |> List.iter ~f:print_endline;
  [%expect
    {|
    set_global_assignment -name FAMILY "MAX 10"
    set_global_assignment -name DEVICE 10M50DAF484C7G
    set_global_assignment -name TOP_LEVEL_ENTITY my_top
    set_global_assignment -name SDC_FILE my_project.sdc
    |}]
;;

let%expect_test "asynchronous ports are false-pathed, timed ones are not" =
  let module C = Constraints.Make (De10_lite) in
  let sdc = C.sdc () in
  List.iter [ "sw"; "key"; "ledr"; "hex5"; "vga_r"; "dram_dq" ] ~f:(fun port ->
    printf
      "%-8s %s\n"
      port
      (if String.is_substring sdc ~substring:(port ^ "[*]") then "false path" else "timed"));
  [%expect
    {|
    sw       false path
    key      false path
    ledr     false path
    hex5     false path
    vga_r    timed
    dram_dq  timed
    |}]
;;

let%expect_test "[write_all] produces the three files" =
  (* Relative, so this lands in the test's own build directory and doesn't touch
     anything outside it. *)
  let dir = "write_all_output" in
  (try Stdlib.Sys.mkdir dir 0o755 with
   | Sys_error _ -> ());
  let module C = Constraints.Make (De10_lite) in
  C.write_all ~dir ~project:"proj" ~top:"top" ~quartus_version:"18.1";
  Stdlib.Sys.readdir dir
  |> Array.to_list
  |> List.sort ~compare:String.compare
  |> List.iter ~f:print_endline;
  [%expect
    {|
    proj.qpf
    proj.qsf
    proj.sdc
    |}]
;;
