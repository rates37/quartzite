(* test_quartus_message.ml *)

(* The .qmsg parser, run against the files a Quartus Prime Lite 18.1 compile of the
   blinker wrote into its db/ directory. *)

open! Core
open Quartzite

let messages = lazy (Quartus_message.of_db_dir ~project:"blinker" "reference" |> ok_exn)

let warnings () =
  List.filter (force messages) ~f:(fun (message : Quartus_message.t) ->
    Quartus_message.compare_severity message.severity Warning >= 0)
;;

let%expect_test "how many of each severity" =
  List.map (force messages) ~f:(fun message -> message.severity)
  |> List.sort_and_group ~compare:Quartus_message.compare_severity
  |> List.iter ~f:(fun group ->
    print_s
      [%message
        ""
          ~_:(List.hd_exn group : Quartus_message.severity)
          ~count:(List.length group : int)]);
  [%expect
    {|
    (Info (count 190))
    (Extra_info (count 9))
    (Warning (count 31))
    |}]
;;

let%expect_test "every warning, by code" =
  (* Sub-messages are flattened in. Hence 13410 appears once per stuck pin. *)
  List.map (warnings ()) ~f:(fun message -> message.code)
  |> List.sort_and_group ~compare:Int.compare
  |> List.iter ~f:(fun group ->
    printf "%6d x%d\n" (List.hd_exn group) (List.length group));
  [%expect
    {|
     13024 x1
     13410 x20
     15610 x2
     15714 x1
     18236 x4
     21074 x1
    169177 x1
    292013 x1
    |}]
;;

let%expect_test "a message keeps its severity, symbol, tool and text" =
  List.find_exn (force messages) ~f:(fun message -> message.code = 169177)
  |> fun message ->
  print_s [%sexp (message : Quartus_message.t)];
  [%expect
    {|
    ((severity Warning) (code 169177)
     (symbol WFIOMGR_FIOMGR_REFER_APPNOTE_447_TOP_LEVEL) (tool Fitter)
     (text
      "15 pins must meet Intel FPGA requirements for 3.3-, 3.0-, and 2.5-V interfaces. For more information, refer to AN 447: Interfacing MAX 10 Devices with 3.3/3.0/2.5-V LVTTL/LVCMOS I/O Systems."))
    |}]
;;

let%expect_test "backslash escapes in the text are unescaped" =
  List.find_exn (force messages) ~f:(fun message -> message.code = 13410)
  |> fun message ->
  print_endline (Quartus_message.to_string_hum message);
  [%expect {| Warning (13410): Pin "hex0[7]" is stuck at VCC [Design Software] |}]
;;

let%expect_test "a file that is not a .qmsg fails rather than parsing partially" =
  print_s
    [%sexp (Quartus_message.of_qmsg_file "reference/blinker.sta.rpt" : _ Or_error.t)];
  [%expect
    {|
    (Error
     ("Cannot parse a Quartus message file" (file reference/blinker.sta.rpt)
      (problem "expected a record starting with {") (at_character 0)))
    |}]
;;

let%expect_test "a directory with no .qmsg in it yields no messages" =
  print_s
    [%sexp
      (Quartus_message.of_db_dir ~project:"nothing" "reference"
       : Quartus_message.t list Or_error.t)];
  [%expect {| (Ok ()) |}]
;;

let%expect_test "a directory that does not exist is an error" =
  (match Quartus_message.of_db_dir "reference/no-such-db" with
   | Ok _ -> print_endline "unexpectedly succeeded"
   | Error error ->
     (* The message names a path, so print only the shape of the error. *)
     print_endline (List.hd_exn (String.split_lines (Error.to_string_hum error))));
  [%expect {| ("Cannot read the Quartus db directory" (dir reference/no-such-db) |}]
;;
