(* test_report.ml *)

(* The report parser, run against trimmed copies of real Quartus 18.1 output so it can be
   tested without a compile.

   The fixtures are named blinker because that is the project name Quartus compiled, and
   it appears inside the files, in the panel headings and the hierarchy names. The example
   they came from is now examples/de10_lite/board_tour. Renaming the fixtures would mean
   recapturing them from a fresh compile, moving every number in this file for a reason
   unrelated to the parser. *)

open! Core
open Quartzite

let blinker =
  lazy
    (Report.of_strings
       ~map:(In_channel.read_all "reference/blinker.map.rpt")
       ~pin:(In_channel.read_all "reference/blinker.pin")
       ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
       ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
       ()
     |> ok_exn)
;;

let%expect_test "resources" =
  print_s [%sexp (Report.resources (force blinker) : Report.resources)];
  [%expect
    {|
    ((logic_elements ((used 113) (available (49760))))
     (registers ((used 47) (available ())))
     (memory_bits ((used 0) (available (1677312))))
     (multipliers ((used 0) (available (288))))
     (pins ((used 73) (available (360)))) (plls ((used 0) (available (4)))))
    |}]
;;

let%expect_test "timing, worst case across corners" =
  List.iter
    (Report.timing (force blinker))
    ~f:(fun timing -> print_s [%sexp (timing : Report.timing)]);
  [%expect
    {|
    ((clock clk50) (fmax_mhz (218.25)) (restricted_fmax_mhz (218.25))
     (setup_slack_ns (15.418)) (hold_slack_ns (0.152)))
    |}]
;;

let%expect_test "the whole thing, readably" =
  print_string (Report.to_string_hum (force blinker));
  [%expect
    {|
    resources
      logic elements 113 / 49,760 (< 1%)
      registers      47
      memory bits    0 / 1,677,312 (0%)
      multipliers    0 / 288 (0%)
      pins           73 / 360 (20%)
      plls           0 / 4 (0%)
    timing
      clk50      fmax 218.25 MHz (restricted 218.25), worst setup 15.418 ns, worst hold 0.152 ns
        Fast 1200mV 0C         clk50    setup 18.080   hold 0.152
        Slow 1200mV 0C         clk50    setup 15.761   hold 0.312
        Slow 1200mV 85C        clk50    setup 15.418   hold 0.347
    worst paths
      hold  clk50       0.152 ns  _144 -> _144  (Fast 1200mV 0C)
      hold  clk50       0.152 ns  _137[3] -> _137[3]  (Fast 1200mV 0C)
      hold  clk50       0.152 ns  _137[1] -> _137[1]  (Fast 1200mV 0C)
      hold  clk50       0.153 ns  _137[0] -> _137[0]  (Fast 1200mV 0C)
      hold  clk50       0.157 ns  _67[0] -> _67[0]  (Fast 1200mV 0C)
    area by entity
      |de10_lite_top                             112 logic,    47 registers,      0 memory bits
      |de10_lite_top|blinker:blinker             101 logic,    39 registers,      0 memory bits
    |}]
;;

let%expect_test "unconstrained paths and warnings" =
  print_s [%sexp (Report.unconstrained_paths (force blinker) : string list)];
  print_s
    [%sexp
      (Report.messages_at_least (force blinker) Critical_warning : Quartus_message.t list)];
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
  (* Negative control. Flip the sign of one slack in the sample and check the assertion
     notices. The same slack appears in the fast corner's hold summary and in its path
     panel, so one replacement flips both and the error carries the paths as well as
     the number. *)
  let timing =
    In_channel.read_all "reference/blinker.sta.rpt"
    |> String.substr_replace_all ~pattern:"; 0.152 ;" ~with_:"; -0.152 ;"
  in
  let report =
    Report.of_strings ~timing ~fitter:(In_channel.read_all "reference/blinker.fit.rpt") ()
    |> ok_exn
  in
  print_s
    [%message
      "worst hold, ns"
        ~_:((List.hd_exn (Report.timing report)).hold_slack_ns : float option)];
  (match Report.assert_meets_timing report with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("worst hold, ns" (-0.152))
    ("Design does not meet timing" ((clk50 hold -0.152))
     (worst_paths
      (((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _144)
        (to_ _144) (slack_ns -0.152))
       ((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _137[3])
        (to_ _137[3]) (slack_ns -0.152))
       ((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _137[1])
        (to_ _137[1]) (slack_ns -0.152))))
     (worst_corner_per_clock
      (("Fast 1200mV 0C" ((clk50 (18.08) (-0.152))))
       ("Slow 1200mV 0C" ((clk50 (15.761) (0.312))))
       ("Slow 1200mV 85C" ((clk50 (15.418) (0.347)))))))
    |}]
;;

(* A compile where the analyser produced nothing: the fitter ran and placed the design, and
   the .sta.rpt has no Fmax, setup or hold summary in it at all. Every assertion made of
   an empty result passes, which is why this is a committed fixture rather than a string
   built in the test. *)
let unanalysed =
  lazy
    (Report.of_strings
       ~timing:(In_channel.read_all "reference/unanalysed.sta.rpt")
       ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
       ()
     |> ok_exn)
;;

let%expect_test "a report with no timing tables still parses, and reports no timing" =
  let report = force unanalysed in
  print_s [%sexp (Report.resources report : Report.resources)];
  print_s [%sexp (Report.timing report : Report.timing list)];
  [%expect
    {|
    ((logic_elements ((used 113) (available (49760))))
     (registers ((used 47) (available ())))
     (memory_bits ((used 0) (available (1677312))))
     (multipliers ((used 0) (available (288))))
     (pins ((used 73) (available (360)))) (plls ((used 0) (available (4)))))
    ()
    |}]
;;

let%expect_test "[assert_meets_timing] raises on a report with no timing at all" =
  (match Report.assert_meets_timing (force unanalysed) with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("The timing report has no clocks in it, so nothing was analysed"
     (read ("the strings passed to [of_strings]"))
     (hint
      "check that the .sdc constrains a clock the design actually has, and that the timing analyser ran to completion"))
    |}]
;;

let%expect_test "[assert_meets_timing] raises on a clock with no slack summary" =
  (* An Fmax summary but nothing else in output. The analyser found the clock, so it
     appears in [timing], but neither check was made of it. *)
  let timing =
    {|
+--------------------------------------------------+
; Slow 1200mV 85C Model Fmax Summary               ;
+------------+-----------------+------------+------+
; Fmax       ; Restricted Fmax ; Clock Name ; Note ;
+------------+-----------------+------------+------+
; 218.25 MHz ; 218.25 MHz      ; clk50      ;      ;
+------------+-----------------+------------+------+
|}
  in
  let report =
    Report.of_strings ~timing ~fitter:(In_channel.read_all "reference/blinker.fit.rpt") ()
    |> ok_exn
  in
  print_s [%sexp (Report.timing report : Report.timing list)];
  (* A missing figure prints as a dash. *)
  print_string (Report.to_string_hum report);
  (match Report.assert_meets_timing report with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    (((clock clk50) (fmax_mhz (218.25)) (restricted_fmax_mhz (218.25))
      (setup_slack_ns ()) (hold_slack_ns ())))
    resources
      logic elements 113 / 49,760 (< 1%)
      registers      47
      memory bits    0 / 1,677,312 (0%)
      multipliers    0 / 288 (0%)
      pins           73 / 360 (20%)
      plls           0 / 4 (0%)
    timing
      clk50      fmax 218.25 MHz (restricted 218.25), worst setup - ns, worst hold - ns
    ("The timing report has a clock with no slack summary, so that check was never made"
     (missing ((clk50 setup) (clk50 hold)))
     (read ("the strings passed to [of_strings]"))
     (hint
      "the analyser reports a clock without a summary when it found no path to analyse for that check"))
    |}]
;;

let%expect_test "[assert_fully_constrained]" =
  (* The blinker constrains everything it has, so it passes. *)
  Report.assert_fully_constrained (force blinker);
  print_endline "fully constrained";
  (match Report.assert_fully_constrained (force unanalysed) with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    fully constrained
    ("The timing analyser left part of the design unconstrained"
     ("Unconstrained Clocks (setup 1, hold 1)"
      "Unconstrained Input Ports (setup 12, hold 12)"
      "Unconstrained Input Port Paths (setup 47, hold 47)"
      "Unconstrained Output Ports (setup 61, hold 61)"
      "Unconstrained Output Port Paths (setup 61, hold 61)")
     (read ("the strings passed to [of_strings]"))
     (hint
      "an unconstrained path is not analysed at all, so timing closure says nothing about it; constrain it in the .sdc or false-path it deliberately"))
    |}]
;;

let%expect_test "[assert_fits_within]" =
  let report = force blinker in
  let budget : Capacity.t =
    { logic_elements = 200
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

let%expect_test "[assert_fits_within_fraction] measures against the report's own totals" =
  let report = force blinker in
  (* The blinker uses 113 of 49,760 logic elements and 73 of 360 pins, so it is under a
     fifth of the part everywhere. *)
  Report.assert_fits_within_fraction report ~fraction:0.25;
  print_endline "fits in a quarter of the part";
  (* The pins are the tightest at 20.3 per cent, and nothing else is close. *)
  (match Report.assert_fits_within_fraction report ~fraction:0.2 with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  (match Report.assert_fits_within_fraction report ~fraction:0.001 with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    fits in a quarter of the part
    ("Design uses more of the part than allowed"
     (allowed "20.0% of each resource") ((pins 73 360)))
    ("Design uses more of the part than allowed"
     (allowed "0.1% of each resource")
     (("logic elements" 113 49760) (pins 73 360)))
    |}]
;;

let%expect_test "[assert_fits_within_fraction] rejects a fraction that is not one" =
  (match Report.assert_fits_within_fraction (force blinker) ~fraction:90. with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("A fraction of the part is between 0 and 1" (given 90)
     (hint
      "0.9 means 90 per cent of each resource the fit report gives a total for"))
    |}]
;;

(* The two independent statements of what a 10M50 holds: the part record, transcribed from
   the device overview and read before a compile, and the denominators the fitter printed
   after placing a design on the real part. This is what settles the numbers. *)

let%expect_test "[assert_capacity_matches] against the 10M50's declared capacity" =
  print_s [%sexp (Quartzite_max10.Device_10m50.capacity : Capacity.t)];
  Report.assert_capacity_matches (force blinker) Quartzite_max10.Device_10m50.capacity;
  print_endline "the device and the fitter agree";
  [%expect
    {|
    ((logic_elements 49760) (registers 49760) (memory_bits 1677312)
     (multipliers 288) (pins 360) (plls 4))
    the device and the fitter agree
    |}]
;;

let%expect_test "[assert_capacity_matches] against the EP4CE115's declared capacity" =
  (* The DE2-115 fixture is the Fitter Summary and nothing else, since the denominators are
     the only thing it is here for. *)
  let report =
    Report.of_strings
      ~timing:""
      ~fitter:(In_channel.read_all "reference/de2_115_board_tour.fit.rpt")
      ()
    |> ok_exn
  in
  print_s [%sexp (Quartzite_cyclone4.Device_ep4ce115.capacity : Capacity.t)];
  Report.assert_capacity_matches report Quartzite_cyclone4.Device_ep4ce115.capacity;
  print_endline "the device and the fitter agree";
  [%expect
    {|
    ((logic_elements 114480) (registers 114480) (memory_bits 3981312)
     (multipliers 532) (pins 529) (plls 4))
    the device and the fitter agree
    |}]
;;

let%expect_test "[assert_capacity_matches] names a resource the device has wrong" =
  let declared =
    { Quartzite_max10.Device_10m50.capacity with logic_elements = 49_670; plls = 2 }
  in
  (match Report.assert_capacity_matches (force blinker) declared with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  (* A capacity declaring nothing leaves the check with nothing to compare, which is a
     failure rather than a pass. *)
  (match Report.assert_capacity_matches (force blinker) Capacity.none with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("The device declares a different capacity from the one the fitter reported"
     (((resource "logic elements") (declared 49670) (fitter_reported 49760))
      ((resource plls) (declared 2) (fitter_reported 4)))
     (read ("the strings passed to [of_strings]"))
     (hint
      "the fitter is right about the part it fitted; correct the device module, which is where the numbers a design is checked against before a compile come from"))
    ("Nothing in the fitter report and the declared capacity could be compared"
     (read ("the strings passed to [of_strings]"))
     (hint
      "either the report carries no totals or the device declares none, so this check confirmed nothing"))
    |}]
;;

(* The fixture directory holds two projects' timing reports. *)

let%expect_test "a directory holding two projects' reports errors rather than picking one"
  =
  (match Report.of_output_dir "reference" with
   | Ok _ -> print_endline "unexpectedly read one of them"
   | Error error -> print_s [%sexp (error : Error.t)]);
  [%expect
    {|
    ("More than one project has written this report to the output directory"
     (dir reference) (looked_for *.sta.rpt)
     (found (blinker.sta.rpt unanalysed.sta.rpt))
     (hint "pass [~project] to say which one to read"))
    |}]
;;

let%expect_test "[~project] reads that project's reports" =
  (match Report.of_output_dir ~project:"blinker" "reference" with
   | Ok report -> print_s [%sexp (Report.resources report : Report.resources)]
   | Error error -> print_s [%sexp (error : Error.t)]);
  [%expect
    {|
    ((logic_elements ((used 113) (available (49760))))
     (registers ((used 47) (available ())))
     (memory_bits ((used 0) (available (1677312))))
     (multipliers ((used 0) (available (288))))
     (pins ((used 73) (available (360)))) (plls ((used 0) (available (4)))))
    |}]
;;

let%expect_test "[~project] names the report it could not find" =
  (* The unanalysed timing report has no fitter report beside it. *)
  (match Report.of_output_dir ~project:"unanalysed" "reference" with
   | Ok _ -> print_endline "unexpectedly found a fitter report"
   | Error error -> print_s [%sexp (error : Error.t)]);
  [%expect
    {|
    ("No such report in the output directory" (dir reference)
     (looked_for unanalysed.fit.rpt)
     (found (blinker.fit.rpt de2_115_board_tour.fit.rpt))
     (hint "has the project been compiled?"))
    |}]
;;

let%expect_test "[timing_of_output_dir] reads a timing report with no fit beside it" =
  (* What a directory looks like after [Toolchain.sta] on a project whose fitter report
     is not there: the analyser rewrote the .sta.rpt and nothing else. *)
  (match Report.timing_of_output_dir ~project:"unanalysed" "reference" with
   | Error error -> print_s [%sexp (error : Error.t)]
   | Ok report ->
     print_s [%message "clocks" ~_:(List.length (Report.timing report) : int)];
     print_s [%sexp (Report.resources report : Report.resources)];
     (* Nothing placed the design, so every resource assertion has to say so rather than
        pass on numbers that are not there. *)
     (match Report.assert_fits_within_fraction report ~fraction:0.9 with
      | () -> print_endline "did not raise"
      | exception exn -> print_s [%sexp (exn : exn)]));
  (* Reading the blinker the same way finds the .fit.rpt beside it and uses it. *)
  (match Report.timing_of_output_dir ~project:"blinker" "reference" with
   | Error error -> print_s [%sexp (error : Error.t)]
   | Ok report ->
     print_s [%sexp ((Report.resources report).logic_elements : Report.usage)]);
  [%expect
    {|
    (clocks 0)
    ((logic_elements ((used 0) (available ())))
     (registers ((used 0) (available ())))
     (memory_bits ((used 0) (available ())))
     (multipliers ((used 0) (available ()))) (pins ((used 0) (available ())))
     (plls ((used 0) (available ()))))
    ("The fitter report gives no capacity for any resource, so nothing was checked"
     (read (reference/unanalysed.sta.rpt))
     (hint
      "the Fitter Summary writes each figure as \"used / available\"; check that the report is a fitter report and that it parsed"))
    ((used 113) (available (49760)))
    |}]
;;

let with_messages =
  lazy (Report.of_output_dir ~db_dir:"reference" ~project:"blinker" "reference" |> ok_exn)
;;

let blinker_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the unused HEX segments"
    ; Message_policy.allow 13410 ~because:"the individual stuck pins under 13024"
    ; Message_policy.allow
        15610
        ~because:"clock2_50 and clock_adc_10 drive nothing in this design"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, from the pins Quartus adds itself"
    ; Message_policy.allow 18236 ~because:"NUM_PARALLEL_PROCESSORS unset"
    ; Message_policy.allow 21074 ~because:"the two input pins behind 15610"
    ; Message_policy.allow
        169177
        ~because:"AN 447: the 3.3 V interface note every DE10-Lite design emits"
    ; Message_policy.allow 292013 ~because:"LogicLock needs a subscription licence"
    ]
;;

let%expect_test "the policy accepts exactly the codes it is given" =
  let policy = blinker_policy in
  Report.assert_no_unexpected_messages (force with_messages) ~policy;
  print_endline "no unexpected messages";
  (* Drop one rule from the policy, and that warning has to be named. *)
  (match
     Report.assert_no_unexpected_messages
       (force with_messages)
       ~policy:
         { policy with
           rules = List.filter policy.rules ~f:(fun rule -> rule.code <> 169177)
         }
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

(* Quartus records the same critical warning twice: as a plain line at the top of the
   .fit.rpt, and as a record in db/<project>.fit.qmsg. A report built from an output
   directory has both, one built from text alone has only the first. *)

let critical_warning_line =
  "Critical Warning (169026): The Fitter cannot place 2 periphery component(s) due to \
   conflicts with existing constraints"
;;

let critical_warning_qmsg =
  {|{ "Critical Warning" "WFIOMGR_FITTER_CANNOT_PLACE_PERIPHERY" "" "The Fitter cannot place 2 periphery component(s) due to conflicts with existing constraints" { } { } 0 169026 "" 0 0 "Fitter" 0 -1 1788696627662 ""}|}
;;

let fitter_with_critical_warning =
  lazy (critical_warning_line ^ "\n" ^ In_channel.read_all "reference/blinker.fit.rpt")
;;

let%expect_test "one critical warning, whether it came from db/ or from the report text" =
  let dir = Core_unix.mkdtemp "quartzite_report" in
  let db = dir ^/ "db" in
  Core_unix.mkdir db;
  Out_channel.write_all
    (dir ^/ "critical.sta.rpt")
    ~data:(In_channel.read_all "reference/blinker.sta.rpt");
  Out_channel.write_all
    (dir ^/ "critical.fit.rpt")
    ~data:(force fitter_with_critical_warning);
  Out_channel.write_all (db ^/ "critical.fit.qmsg") ~data:critical_warning_qmsg;
  let structured = Report.of_output_dir ~db_dir:db ~project:"critical" dir |> ok_exn in
  let scraped =
    Report.of_strings
      ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
      ~fitter:(force fitter_with_critical_warning)
      ()
    |> ok_exn
  in
  let show name report =
    printf "%s\n" name;
    List.iter (Report.messages_at_least report Critical_warning) ~f:(fun message ->
      printf "  %s\n" (Quartus_message.to_string_hum message));
    (* The whole printed report must name the code once, not once per source. *)
    let printed = Report.to_string_hum report in
    printf
      "  printed %d time(s)\n"
      (List.count (String.split_lines printed) ~f:(fun line ->
         String.is_substring line ~substring:"169026"))
  in
  show "from db/" structured;
  show "from the report text" scraped;
  Array.iter (Stdlib.Sys.readdir db) ~f:(fun entry -> Stdlib.Sys.remove (db ^/ entry));
  Core_unix.rmdir db;
  Array.iter (Stdlib.Sys.readdir dir) ~f:(fun entry -> Stdlib.Sys.remove (dir ^/ entry));
  Core_unix.rmdir dir;
  [%expect
    {|
    from db/
      Critical Warning (169026): The Fitter cannot place 2 periphery component(s) due to conflicts with existing constraints [Fitter]
      printed 1 time(s)
    from the report text
      Critical Warning (169026): The Fitter cannot place 2 periphery component(s) due to conflicts with existing constraints []
      printed 1 time(s)
    |}]
;;

let%expect_test "the fallback is dropped as soon as there are structured messages" =
  (* The fixture's own .fit.rpt has no critical warning in it, so this is the ordinary
     case: the .qmsg files are the whole answer. *)
  let report = force with_messages in
  printf
    "critical warnings %d, warnings and worse %d\n"
    (List.length (Report.messages_at_least report Critical_warning))
    (List.length (Report.messages_at_least report Warning));
  [%expect {| critical warnings 0, warnings and worse 31 |}]
;;

let%expect_test "worst paths" =
  List.iter
    (Report.worst_paths ~count:3 (force blinker))
    ~f:(fun path -> print_s [%sexp (path : Report.path)]);
  [%expect
    {|
    ((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _144) (to_ _144)
     (slack_ns 0.152))
    ((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _137[3])
     (to_ _137[3]) (slack_ns 0.152))
    ((clock clk50) (corner "Fast 1200mV 0C") (kind Hold) (from_ _137[1])
     (to_ _137[1]) (slack_ns 0.152))
    |}]
;;

let%expect_test "area by entity" =
  List.iter
    (Report.usage_by_entity (force blinker))
    ~f:(fun entity -> print_s [%sexp (entity : Report.entity_usage)]);
  [%expect
    {|
    ((entity |de10_lite_top) (logic_elements 112) (registers 47) (memory_bits 0))
    ((entity |de10_lite_top|blinker:blinker) (logic_elements 101) (registers 39)
     (memory_bits 0))
    |}]
;;

let%expect_test "the pin-out file" =
  let assignments = Report.pin_assignments (force blinker) in
  printf
    "%d rows, %d of them user assignments\n"
    (List.length assignments)
    (List.count assignments ~f:(fun assignment -> assignment.user_assigned));
  List.filter assignments ~f:(fun assignment ->
    List.mem
      [ "ledr[0]"; "key[1]"; "RESERVED_INPUT"; "~ALTERA_TDO~" ]
      assignment.name
      ~equal:String.equal)
  |> List.iter ~f:(fun assignment -> print_s [%sexp (assignment : Report.pin_assignment)]);
  [%expect
    {|
    77 rows, 73 of them user assignments
    ((name key[1]) (location A7) (direction input)
     (io_standard (Schmitt_trigger_3v3)) (io_bank (7)) (user_assigned true))
    ((name ledr[0]) (location A8) (direction output) (io_standard (Lvttl_3v3))
     (io_bank (7)) (user_assigned true))
    ((name RESERVED_INPUT) (location A2) (direction "") (io_standard ())
     (io_bank (8)) (user_assigned false))
    ((name ~ALTERA_TDO~) (location M5) (direction output)
     (io_standard (Lvttl_3v3)) (io_bank (1B)) (user_assigned false))
    |}]
;;

let%expect_test "[assert_pins_honoured] against the board's own table" =
  Report.assert_pins_honoured (force blinker) Quartzite_de10_lite.De10_lite.Pins.all;
  print_endline "every pin went where the board asked";
  (* The .pin file writes "A8" where the board writes "PIN_A8", so the same pin has to
     match whichever way round its location is spelled. *)
  Report.assert_pins_honoured
    (force blinker)
    [ Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "P11" ];
  print_endline "and matches a location written without the PIN_ prefix";
  [%expect
    {|
    every pin went where the board asked
    and matches a location written without the PIN_ prefix
    |}]
;;

let%expect_test "[assert_pins_honoured] names every pin Quartus placed differently" =
  (* Negative control, one break of each kind: 
      * a location the fitter did not use
      * an I/O standard it did not use
      * a port that is not in the design at all. *)
  let broken =
    Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_B8"
    :: Pin.scalar ~port:"dram_cke" ~io_standard:Lvttl_3v3 "PIN_L14"
    :: Pin.bus ~port:"ledr" ~io_standard:Volts_2v5 [ "PIN_A8" ]
  in
  (match Report.assert_pins_honoured (force blinker) broken with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("Quartus did not honour every pin assignment"
     ((clock_50 (Placed_elsewhere (asked B8) (placed P11)))
      (dram_cke Not_assigned)
      (ledr[0] (Wrong_io_standard (asked Volts_2v5) (placed (Lvttl_3v3)))))
     (hint
      "a pin reported as [Not_assigned] names a port that is not in the generated Verilog, either because the design does not drive it or because the name differs"))
    |}]
;;

let%expect_test "[assert_pins_honoured] with no .pin file says so" =
  let no_pin_file =
    Report.of_strings
      ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
      ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
      ()
    |> ok_exn
  in
  (match
     Report.assert_pins_honoured no_pin_file Quartzite_de10_lite.De10_lite.Pins.all
   with
   | () -> print_endline "unexpectedly passed on an empty comparison"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("No pin-out file was read, so nothing about the placement can be checked"
     (hint
      "point [of_output_dir] at an output directory containing <project>.pin, or pass ~pin to [of_strings]"))
    |}]
;;
