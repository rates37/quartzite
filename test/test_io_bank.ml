(* test_io_bank.ml *)
open! Core
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite

let pin_banks = Quartzite_max10.Banks_10m50daf484.pin_banks

let show result =
  match result with
  | Ok () -> print_endline "ok"
  | Error error -> print_endline (Error.to_string_hum error)
;;

let%expect_test "the supply voltage of each I/O standard" =
  List.iter Io_standard.all_known ~f:(fun standard ->
    printf
      "%-22s %s\n"
      (Io_standard.to_qsf_string standard)
      (match Io_bank.vccio_volts standard with
       | Some volts -> Printf.sprintf "%.1f V" volts
       | None -> "unknown"));
  [%expect
    {|
    3.3-V LVTTL            3.3 V
    3.3-V LVCMOS           3.3 V
    3.3 V SCHMITT TRIGGER  3.3 V
    3.0-V LVTTL            3.0 V
    3.0-V LVCMOS           3.0 V
    2.5 V                  2.5 V
    1.8 V                  1.8 V
    1.5 V                  1.5 V
    1.2 V                  1.2 V
    LVDS                   unknown
    SSTL-2 Class I         2.5 V
    SSTL-18 Class I        1.8 V
    |}]
;;

(* The DE10-Lite's keys are Schmitt-trigger inputs and its LEDs are LVTTL, and they share
   bank 7 on the real board. Comparing constructors rather than voltages would reject the
   board that Intel ships. *)
let%expect_test "different standards at the same voltage share a bank" =
  show
    (Io_bank.check
       ~pin_banks
       [ Pin.scalar ~port:"ledr" ~io_standard:Lvttl_3v3 "PIN_A8"
       ; Pin.scalar ~port:"key" ~io_standard:Schmitt_trigger_3v3 "PIN_B8"
       ; Pin.scalar ~port:"hex1" ~io_standard:Lvcmos_3v3 "PIN_A16"
       ]);
  [%expect {| ok |}]
;;

let%expect_test "the DE10-Lite's own table" =
  show (Io_bank.check ~pin_banks De10_lite.Pins.all);
  print_s [%sexp (Io_bank.unknown_vccio De10_lite.Pins.all : Pin.t list)];
  [%expect
    {|
    ok
    ()
    |}]
;;

(* The failure the library exists to catch: one pin transcribed at the wrong voltage into
   a bank of pins at another. Quartus reports this as error 169026 after the fitter has
   run, and names only the pin it rejected. *)
let%expect_test "one pin at the wrong voltage in a bank of 3.3 V pins" =
  let broken =
    List.map De10_lite.Pins.all ~f:(fun (pin : Pin.t) ->
      if String.equal (Pin.name pin) "hex3[3]"
      then { pin with io_standard = Volts_2v5 }
      else pin)
  in
  show (Io_bank.check ~pin_banks broken);
  [%expect
    {|
    I/O bank 7 has pins requiring different supply voltages
      3.3 V: sw[0] (PIN_C10), and 38 others
      2.5 V: hex3[3] (PIN_C19)
    |}]
;;

let%expect_test "two banks in conflict are reported separately" =
  show
    (Io_bank.check
       ~pin_banks
       [ Pin.scalar ~port:"ledr" ~io_standard:Lvttl_3v3 "PIN_A8" (* bank 7 *)
       ; Pin.scalar ~port:"a" ~io_standard:Volts_2v5 "PIN_A7" (* bank 7 *)
       ; Pin.scalar ~port:"b" ~io_standard:Lvttl_3v3 "PIN_A21" (* bank 6 *)
       ; Pin.scalar ~port:"c" ~io_standard:Volts_1v8 "PIN_B21" (* bank 6 *)
       ]);
  [%expect
    {|
    I/O bank 6 has pins requiring different supply voltages
      3.3 V: b (PIN_A21)
      1.8 V: c (PIN_B21)

    I/O bank 7 has pins requiring different supply voltages
      3.3 V: ledr (PIN_A8)
      2.5 V: a (PIN_A7)
    |}]
;;

(* A location with no bank is either not a pin of this package or one that carries power
   rather than signal. Either way the pin table is wrong. *)
let%expect_test "a location the package has no signal pin at" =
  show
    (Io_bank.check
       ~pin_banks
       [ Pin.scalar ~port:"ledr" ~io_standard:Lvttl_3v3 "PIN_A8"
       ; Pin.scalar ~port:"typo" ~io_standard:Lvttl_3v3 "PIN_ZZ9"
       ; Pin.scalar ~port:"on_a_ground_pin" ~io_standard:Lvttl_3v3 "PIN_A1"
       ]);
  [%expect
    {|
    typo (PIN_ZZ9) is assigned to a location this package has no signal pin at
    on_a_ground_pin (PIN_A1) is assigned to a location this package has no signal pin at
    |}]
;;

(* Quartus writes "A8" in a .pin file and "PIN_A8" in a .qsf, so the check accepts either
   on either side. *)
let%expect_test "both spellings of a location" =
  show
    (Io_bank.check
       ~pin_banks:[ "PIN_A8", "7"; "a7", "7" ]
       [ Pin.scalar ~port:"ledr" ~io_standard:Lvttl_3v3 "a8"
       ; Pin.scalar ~port:"key" ~io_standard:Volts_2v5 "PIN_A7"
       ]);
  [%expect
    {|
    I/O bank 7 has pins requiring different supply voltages
      3.3 V: ledr (a8)
      2.5 V: key (PIN_A7)
    |}]
;;

(* A standard whose supply voltage isn't known can't be compared against anything, so it
   is left out. *)
let%expect_test "standards with no known voltage are skipped" =
  let pins =
    [ Pin.scalar ~port:"ledr" ~io_standard:Lvttl_3v3 "PIN_A8"
    ; Pin.scalar ~port:"differential" ~io_standard:Lvds "PIN_A7"
    ; Pin.scalar ~port:"exotic" ~io_standard:(Other "1.5 V PCML") "PIN_A9"
    ]
  in
  show (Io_bank.check ~pin_banks pins);
  List.iter (Io_bank.unknown_vccio pins) ~f:(fun pin -> print_endline (Pin.name pin));
  [%expect
    {|
    ok
    differential
    exotic
    |}]
;;

(* The bank map is keyed by string because MAX 10 splits bank 1 into 1A and 1B. *)
let%expect_test "banks that are not numbers" =
  print_s
    [%sexp
      (List.filter_map pin_banks ~f:(fun (location, bank) ->
         Option.some_if (Option.is_none (Int.of_string_opt bank)) (location, bank))
       |> List.map ~f:snd
       |> List.dedup_and_sort ~compare:String.compare
       : string list)];
  [%expect {| (1A 1B) |}]
;;
