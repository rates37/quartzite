(* test_baseline.ml *)

(* The baseline is read and written as a sexp, so the file format is the first thing
   tested: it is committed beside a design and read back by a later build. Everything
   after that is [diff] against a copy of one build with one figure changed, which is the
   shape of every real comparison. *)

open! Core
open Quartzite

let blinker =
  lazy
    (Report.of_strings
       ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
       ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
       ()
     |> ok_exn
     |> Baseline.of_report)
;;

let diff ?(tolerance = Baseline.default_tolerance) old_ new_ =
  match Baseline.diff ~old_ ~new_ ~tolerance with
  | Ok comparison -> print_string (Baseline.to_string_hum comparison)
  | Error error -> print_s [%sexp (error : Error.t)]
;;

let with_logic_elements (t : Baseline.t) used =
  { t with
    resources =
      { t.resources with logic_elements = { t.resources.logic_elements with used } }
  }
;;

let with_fmax (t : Baseline.t) fmax_mhz =
  { t with
    timing =
      List.map t.timing ~f:(fun timing ->
        { timing with fmax_mhz = Some fmax_mhz; restricted_fmax_mhz = Some fmax_mhz })
  }
;;

let%expect_test "what a baseline file holds" =
  print_s [%sexp (force blinker : Baseline.t)];
  [%expect
    {|
    ((resources
      ((logic_elements ((used 113) (available (49760))))
       (registers ((used 47) (available ())))
       (memory_bits ((used 0) (available (1677312))))
       (multipliers ((used 0) (available (288))))
       (pins ((used 73) (available (360)))) (plls ((used 0) (available (4))))))
     (timing
      (((clock clk50) (fmax_mhz (218.25)) (restricted_fmax_mhz (218.25))
        (setup_slack_ns (15.418)) (hold_slack_ns (0.152))))))
    |}]
;;

let%expect_test "written and read back" =
  let dir = Core_unix.mkdtemp "baseline" in
  let file = dir ^/ "blinker.baseline" in
  Baseline.save (force blinker) ~file |> ok_exn;
  print_s
    [%sexp
      (Baseline.load file |> Or_error.map ~f:(Baseline.equal (force blinker))
       : bool Or_error.t)];
  (* A file that is not a baseline names itself in the error rather than raising out of
     the sexp parser. *)
  Out_channel.write_all file ~data:"(resources ())\n";
  (match Baseline.load file with
   | Ok _ -> print_endline "read a file that is not a baseline"
   | Error error ->
     print_s
       [%sexp
         (Error.to_string_hum error |> String.is_substring ~substring:"Cannot read"
          : bool)]);
  Stdlib.Sys.remove file;
  Core_unix.rmdir dir;
  [%expect
    {|
    (Ok true)
    true
    |}]
;;

let%expect_test "a build against itself moves nothing" =
  diff (force blinker) (force blinker);
  [%expect
    {|
    figure                         baseline          new        delta
    logic elements                      113          113           +0
    registers                            47           47           +0
    memory bits                           0            0           +0
    multipliers                           0            0           +0
    pins                                 73           73           +0
    plls                                  0            0           +0
    clk50 fmax (MHz)                 218.25       218.25        +0.00
    clk50 setup slack (ns)           15.418       15.418       +0.000  not gated
    clk50 hold slack (ns)             0.152        0.152       +0.000  not gated
    no figure moved further than the tolerance of 5.0% allows
    |}]
;;

let%expect_test "the deltas of a build that grew and slowed down" =
  diff
    (force blinker)
    (with_fmax (with_logic_elements (force blinker) 200) 160.)
    ~tolerance:0.1;
  [%expect
    {|
    figure                         baseline          new        delta
    logic elements                      113          200          +87  regression: 77.0% above the baseline, tolerance 10.0%
    registers                            47           47           +0
    memory bits                           0            0           +0
    multipliers                           0            0           +0
    pins                                 73           73           +0
    plls                                  0            0           +0
    clk50 fmax (MHz)                 218.25       160.00       -58.25  regression: 26.7% below the baseline, tolerance 10.0%
    clk50 setup slack (ns)           15.418       15.418       +0.000  not gated
    clk50 hold slack (ns)             0.152        0.152       +0.000  not gated
    2 figures regressed, marked above
    |}]
;;

let%expect_test "a figure that moved the other way is printed and does not fail" =
  diff (force blinker) (with_fmax (with_logic_elements (force blinker) 90) 240.);
  [%expect
    {|
    figure                         baseline          new        delta
    logic elements                      113           90          -23
    registers                            47           47           +0
    memory bits                           0            0           +0
    multipliers                           0            0           +0
    pins                                 73           73           +0
    plls                                  0            0           +0
    clk50 fmax (MHz)                 218.25       240.00       +21.75
    clk50 setup slack (ns)           15.418       15.418       +0.000  not gated
    clk50 hold slack (ns)             0.152        0.152       +0.000  not gated
    no figure moved further than the tolerance of 5.0% allows
    |}]
;;

(* The tolerance is what makes the gate survive contact with a real project: Quartus
   places the same design differently between runs, so a figure a per cent or two out is
   the same build. *)
let%expect_test "the tolerance is a fraction of the baseline figure, either side of it" =
  let show used =
    match
      Baseline.diff
        ~old_:(force blinker)
        ~new_:(with_logic_elements (force blinker) used)
        ~tolerance:Baseline.default_tolerance
    with
    | Error error -> print_s [%sexp (error : Error.t)]
    | Ok comparison ->
      printf
        "%3d logic elements: %s\n"
        used
        (match Baseline.regressions comparison with
         | [] -> "within tolerance"
         | changes ->
           List.map changes ~f:(fun (change : Baseline.change) ->
             Option.value_exn change.regression)
           |> String.concat ~sep:", ")
  in
  (* 113 * 1.05 = 118.65. *)
  List.iter [ 113; 118; 119; 200 ] ~f:show;
  [%expect
    {|
    113 logic elements: within tolerance
    118 logic elements: within tolerance
    119 logic elements: 5.3% above the baseline, tolerance 5.0%
    200 logic elements: 77.0% above the baseline, tolerance 5.0%
    |}]
;;

let%expect_test "a clock the new build no longer has, and one it added" =
  let renamed =
    { (force blinker) with
      timing =
        List.map (force blinker).timing ~f:(fun timing ->
          { timing with clock = "clk_pll" })
    }
  in
  diff (force blinker) renamed;
  [%expect
    {|
    figure                         baseline          new        delta
    logic elements                      113          113           +0
    registers                            47           47           +0
    memory bits                           0            0           +0
    multipliers                           0            0           +0
    pins                                 73           73           +0
    plls                                  0            0           +0
    clk50 fmax (MHz)                 218.25            -            -  regression: the new report carries no figure for this
    clk50 setup slack (ns)           15.418            -            -  not gated
    clk50 hold slack (ns)             0.152            -            -  not gated
    clk_pll fmax (MHz)                    -       218.25            -
    clk_pll setup slack (ns)              -       15.418            -  not gated
    clk_pll hold slack (ns)               -        0.152            -  not gated
    1 figure regressed, marked above
    |}]
;;

let%expect_test "a baseline taken on another part is refused rather than compared" =
  let other_part =
    { (force blinker) with
      resources =
        { (force blinker).resources with
          logic_elements = { used = 113; available = Some 114_480 }
        }
    }
  in
  diff (force blinker) other_part;
  diff (force blinker) (force blinker) ~tolerance:(-0.1);
  [%expect
    {|
    ("The baseline was taken on a part of a different size"
     (("logic elements" 49760 114480))
     (hint "write one with [quartzite report -dir DIR -save-baseline FILE]"))
    ("A tolerance is a fraction of the baseline figure, so it cannot be negative"
     (given -0.1)
     (hint
      "0.05 allows five per cent more of a resource and five per cent less Fmax"))
    |}]
;;

let%expect_test "[assert_no_regression] names every figure that moved too far" =
  let comparison =
    Baseline.diff
      ~old_:(force blinker)
      ~new_:(with_logic_elements (force blinker) 400)
      ~tolerance:Baseline.default_tolerance
    |> ok_exn
  in
  (match Baseline.assert_no_regression comparison with
   | () -> print_endline "did not raise"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("The build moved further from the baseline than the tolerance allows"
     (((figure "logic elements") (quantity Count) (old_value (113))
       (new_value (400))
       (regression ("254.0% above the baseline, tolerance 5.0%"))))
     (hint
      "if the change is meant, record the new figures with [quartzite report -dir DIR -save-baseline FILE] and commit them with whatever caused them"))
    |}]
;;
