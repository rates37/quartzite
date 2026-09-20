(* test_message_policy.ml *)
open! Core
open Quartzite

let message ?(tool = "Fitter") severity code text : Quartus_message.t =
  { severity; code; symbol = "SYMBOL"; tool; text }
;;

let compile =
  [ message Info 18236 "Number of processors has not been specified"
  ; message Warning 169177 "Assuming a 3.3-V interface; see AN 447"
  ; message Warning 276027 "Memory has a read-during-write behaviour"
  ; message Critical_warning 169026 "The Fitter cannot place 2 periphery components"
  ]
;;

let show policy =
  List.iter compile ~f:(fun message ->
    print_endline
      (Option.value
         (Message_policy.describe policy message)
         ~default:("(not printed) " ^ Quartus_message.to_string_hum message)));
  match Message_policy.violations policy compile with
  | [] -> print_endline "passes"
  | violations ->
    List.iter violations ~f:(fun ((message : Quartus_message.t), because) ->
      printf
        "fails on %d%s\n"
        message.code
        (Option.value_map because ~default:"" ~f:(fun because ->
           ", promoted because " ^ because)))
;;

let%expect_test "the default policy fails on every warning it was not told about" =
  show Message_policy.empty;
  [%expect
    {|
    (not printed) Info (18236): Number of processors has not been specified [Fitter]
    Warning (169177): Assuming a 3.3-V interface; see AN 447 [Fitter]
    Warning (276027): Memory has a read-during-write behaviour [Fitter]
    Critical Warning (169026): The Fitter cannot place 2 periphery components [Fitter]
    fails on 169177
    fails on 276027
    fails on 169026
    |}]
;;

let%expect_test "a rule demotes, promotes or allows, and its reason is printed" =
  show
    (Message_policy.create
       [ Message_policy.ignore_ 169177 ~because:"AN 447, the board runs its I/O at 3.3 V"
       ; Message_policy.allow
           276027
           ~because:"this design never reads the address it is writing"
       ; Message_policy.error
           18236
           ~because:"a compile that does not use the machine takes four times as long"
       ; Message_policy.allow 169026 ~because:"the pin conflict is expected here"
       ]);
  [%expect
    {|
    Info (18236): Number of processors has not been specified [Fitter] (promoted to an error: a compile that does not use the machine takes four times as long)
    (not printed) Warning (169177): Assuming a 3.3-V interface; see AN 447 [Fitter]
    Warning (276027): Memory has a read-during-write behaviour [Fitter] (allowed: this design never reads the address it is writing)
    Critical Warning (169026): The Fitter cannot place 2 periphery components [Fitter] (allowed: the pin conflict is expected here)
    fails on 18236, promoted because a compile that does not use the machine takes four times as long
    |}]
;;

let%expect_test "a floor of Critical_warning prints plain warnings and fails on the rest" =
  show (Message_policy.create ~fail_at:Critical_warning []);
  [%expect
    {|
    (not printed) Info (18236): Number of processors has not been specified [Fitter]
    Warning (169177): Assuming a 3.3-V interface; see AN 447 [Fitter]
    Warning (276027): Memory has a read-during-write behaviour [Fitter]
    Critical Warning (169026): The Fitter cannot place 2 periphery components [Fitter]
    fails on 169026
    |}]
;;

let%expect_test
    "combining takes the later rule and keeps a floor the later policy leaves alone"
  =
  let board =
    Message_policy.create
      ~fail_at:Critical_warning
      [ Message_policy.allow 169177 ~because:"the board runs its I/O at 3.3 V" ]
  in
  let design =
    Message_policy.create
      [ Message_policy.error 169177 ~because:"this design assigns every pin explicitly" ]
  in
  show (Message_policy.combine board design);
  print_s [%sexp (Message_policy.combine board design : Message_policy.t)];
  [%expect
    {|
    (not printed) Info (18236): Number of processors has not been specified [Fitter]
    Warning (169177): Assuming a 3.3-V interface; see AN 447 [Fitter] (promoted to an error: this design assigns every pin explicitly)
    Warning (276027): Memory has a read-during-write behaviour [Fitter]
    Critical Warning (169026): The Fitter cannot place 2 periphery components [Fitter]
    fails on 169177, promoted because this design assigns every pin explicitly
    fails on 169026
    ((fail_at Critical_warning)
     (rules
      (((code 169177) (action Allow) (because "the board runs its I/O at 3.3 V"))
       ((code 169177) (action Error)
        (because "this design assigns every pin explicitly")))))
    |}]
;;

(* The sexp a [-policy FILE] holds, round-tripped, so a change to the type that would
   stop an existing file reading shows up here. *)
let%expect_test "a policy reads back from the sexp a policy file holds" =
  let text =
    {|((fail_at Critical_warning)
       (rules (((code 169177) (action Allow) (because "AN 447"))
               ((code 10036)  (action Ignore) (because "an unused constant")))))|}
  in
  let policy = Sexp.of_string text |> [%of_sexp: Message_policy.t] in
  print_s [%sexp (policy : Message_policy.t)];
  [%expect
    {|
    ((fail_at Critical_warning)
     (rules
      (((code 169177) (action Allow) (because "AN 447"))
       ((code 10036) (action Ignore) (because "an unused constant")))))
    |}]
;;
