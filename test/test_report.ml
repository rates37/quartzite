(* test_report.ml *)

(* The report parser, run against trimmed copies of real Quartus 18.1 output so it can be
   tested without a compile. *)

open! Core
open Quartzite

let blinker =
  lazy
    (Report.of_strings
       ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
       ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
     |> ok_exn)
;;

let%expect_test "resources" =
  print_s [%sexp (Report.resources (force blinker) : Report.resources)];
  [%expect
    {|
    ((logic_elements 113) (registers 47) (memory_bits 0) (multipliers 0)
     (pins 73) (plls 0))
    |}]
;;

let%expect_test "timing, worst case across corners" =
  List.iter
    (Report.timing (force blinker))
    ~f:(fun timing -> print_s [%sexp (timing : Report.timing)]);
  [%expect
    {|
    ((clock clk50) (fmax_mhz 218.25) (restricted_fmax_mhz 218.25)
     (setup_slack_ns 15.418) (hold_slack_ns 0.152))
    |}]
;;

let%expect_test "the whole thing, readably" =
  print_string (Report.to_string_hum (force blinker));
  [%expect
    {|
    resources
      logic elements 113
      registers      47
      memory bits    0
      multipliers    0
      pins           73
      plls           0
    timing
      clk50      fmax 218.25 MHz (restricted 218.25), worst setup 15.418 ns, worst hold 0.152 ns
        Fast 1200mV 0C         clk50    setup 18.080   hold 0.152
        Slow 1200mV 0C         clk50    setup 15.761   hold 0.312
        Slow 1200mV 85C        clk50    setup 15.418   hold 0.347
    |}]
;;

let%expect_test "unconstrained paths and warnings" =
  print_s [%sexp (Report.unconstrained_paths (force blinker) : string list)];
  print_s [%sexp (Report.critical_warnings (force blinker) : string list)];
  [%expect
    {|
    ()
    ()
    |}]
;;

let%expect_test "[assert_meets_timing] on a design that does" =
  Report.assert_meets_timing (force blinker);
  print_endline "passes";
  [%expect {| passes |}]
;;

let%expect_test "[assert_meets_timing] raises on negative slack" =
  (* Negative control. Flip the sign of one slack in the sample and the assertion has to
     notice; otherwise the test above proves nothing. *)
  let timing =
    In_channel.read_all "reference/blinker.sta.rpt"
    |> String.substr_replace_all ~pattern:"; clk50 ; 0.152 ;" ~with_:"; clk50 ; -0.152 ;"
  in
  let report =
    Report.of_strings ~timing ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
    |> ok_exn
  in
  printf "worst hold is now %.3f ns\n" (List.hd_exn (Report.timing report)).hold_slack_ns;
  (match Report.assert_meets_timing report with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    worst hold is now -0.152 ns
    ("Design does not meet timing" ((clk50 hold -0.152))
     (worst_corner_per_clock
      (("Fast 1200mV 0C" ((clk50 (18.08) (-0.152))))
       ("Slow 1200mV 0C" ((clk50 (15.761) (0.312))))
       ("Slow 1200mV 85C" ((clk50 (15.418) (0.347)))))))
    |}]
;;

let%expect_test "[assert_fits_within]" =
  let report = force blinker in
  let budget =
    { Report.logic_elements = 200
    ; registers = 100
    ; memory_bits = 0
    ; multipliers = 0
    ; pins = 0
    ; plls = 0
    }
  in
  (* Zero means "no budget for this one", so the design fits. *)
  Report.assert_fits_within report budget;
  print_endline "fits";
  (match Report.assert_fits_within report { budget with logic_elements = 100 } with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    fits
    ("Design does not fit within budget" (("logic elements" 113 100)))
    |}]
;;

let%expect_test "a directory with no reports in it" =
  (match Report.of_output_dir "reference" with
   | Ok _ -> print_endline "unexpectedly found a report"
   | Error error -> print_s [%sexp (error : Error.t)]);
  [%expect {| unexpectedly found a report |}]
;;

let with_messages =
  lazy (Report.of_output_dir ~db_dir:"reference" ~project:"blinker" "reference" |> ok_exn)
;;

let%expect_test "the allowlist accepts exactly the codes it is given" =
  let allowed =
    [ 13024 (* Output pins stuck at VCC or GND: the unused HEX segments. *)
    ; 13410 (* The individual stuck pins under it. *)
    ; 15610 (* clock2_50 and clock_adc_10 drive nothing in this design. *)
    ; 15714 (* Incomplete I/O assignments, from the pins Quartus adds itself. *)
    ; 18236 (* NUM_PARALLEL_PROCESSORS unset. *)
    ; 21074 (* The two input pins behind 15610. *)
    ; 169177 (* AN 447: the 3.3 V interface note every DE10-Lite design emits. *)
    ; 292013 (* LogicLock needs a subscription licence. *)
    ]
  in
  Report.assert_no_unexpected_messages (force with_messages) ~allowed;
  print_endline "no unexpected messages";
  (* Drop one code from the list, and that warning has to be named. *)
  (match
     Report.assert_no_unexpected_messages
       (force with_messages)
       ~allowed:(List.filter allowed ~f:(fun code -> code <> 169177))
   with
   | () -> print_endline "unexpectedly passed"
   | exception exn ->
     let message = Exn.to_string exn in
     printf
       "names the code: %b\nnames the text: %b\n"
       (String.is_substring message ~substring:"169177")
       (String.is_substring message ~substring:"AN 447"));
  [%expect
    {|
    no unexpected messages
    names the code: true
    names the text: true
    |}]
;;

let%expect_test "messages_at_least is inclusive of the severity it is given" =
  let count severity =
    List.length (Report.messages_at_least (force with_messages) severity)
  in
  printf "info %d, warning %d, error %d\n" (count Info) (count Warning) (count Error);
  [%expect {| info 230, warning 31, error 0 |}]
;;
