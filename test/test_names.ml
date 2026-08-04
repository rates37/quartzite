(* These strings matter: Quartus won't open a project whose FAMILY it doesn't recognise,
   and an unknown IO_STANDARD fails the fitter. Pinning them here means a typo turns up as
   a diff in review rather than as a tool error much later on. *)

open! Core
open Quartzite

let%expect_test "device families" =
  List.iter Family.all ~f:(fun t ->
    printf !"%{sexp: Family.t} -> %S\n" t (Family.to_string t));
  [%expect
    {|
    Max_10 -> "MAX 10"
    Cyclone_iv_e -> "Cyclone IV E"
    Cyclone_iv_gx -> "Cyclone IV GX"
    Cyclone_10_lp -> "Cyclone 10 LP"
    Cyclone_v -> "Cyclone V"
    |}]
;;

let%expect_test "[Family.of_string] round-trips, and rejects the unknown" =
  List.iter Family.all ~f:(fun t ->
    let round_tripped = Family.of_string (Family.to_string t) in
    if not (Or_error.equal Family.equal round_tripped (Ok t))
    then print_s [%message "did not round-trip" ~_:(t : Family.t)]);
  print_endline "round-tripped";
  print_s [%sexp (Family.of_string "Cyclone IV" : Family.t Or_error.t)];
  [%expect
    {|
    round-tripped
    (Error
     ("Unrecognised device family" "Cyclone IV"
      (known
       ("MAX 10" "Cyclone IV E" "Cyclone IV GX" "Cyclone 10 LP" "Cyclone V"))))
    |}]
;;

let%expect_test "block RAM names and capacities" =
  List.iter Block_ram.all ~f:(fun t ->
    printf "%-6s %7d bits\n" (Block_ram.to_string t) (Block_ram.bits t));
  [%expect
    {|
    M512       512 bits
    M4K       4096 bits
    M9K       9216 bits
    M10K     10240 bits
    M20K     20480 bits
    M144K   147456 bits
    |}]
;;

let%expect_test "IO standards" =
  List.iter Io_standard.all_known ~f:(fun t ->
    printf !"%{sexp: Io_standard.t} -> %S\n" t (Io_standard.to_qsf_string t));
  [%expect
    {|
    Lvttl_3v3 -> "3.3-V LVTTL"
    Lvcmos_3v3 -> "3.3-V LVCMOS"
    Schmitt_trigger_3v3 -> "3.3 V SCHMITT TRIGGER"
    Lvttl_3v0 -> "3.0-V LVTTL"
    Lvcmos_3v0 -> "3.0-V LVCMOS"
    Volts_2v5 -> "2.5 V"
    Volts_1v8 -> "1.8 V"
    Volts_1v5 -> "1.5 V"
    Volts_1v2 -> "1.2 V"
    Lvds -> "LVDS"
    Sstl_2_class_i -> "SSTL-2 Class I"
    Sstl_18_class_i -> "SSTL-18 Class I"
    |}]
;;

let%expect_test "[Io_standard.of_qsf_string] is total, and unknowns round-trip" =
  List.iter Io_standard.all_known ~f:(fun t ->
    if not (Io_standard.equal (Io_standard.of_qsf_string (Io_standard.to_qsf_string t)) t)
    then print_s [%message "did not round-trip" ~_:(t : Io_standard.t)]);
  print_endline "round-tripped";
  let unknown = Io_standard.of_qsf_string "1.35 V" in
  print_s [%sexp (unknown : Io_standard.t)];
  printf "%S\n" (Io_standard.to_qsf_string unknown);
  [%expect
    {|
    round-tripped
    (Other "1.35 V")
    "1.35 V"
    |}]
;;
