(* test_reset.ml *)
open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module Attribute = Quartzite_max10.Attribute

(* An [always @(posedge clock or posedge ...)] block is asynchronous assertion,
   and the chain of two registers between [locked] and the output is synchronous
   release. A synthesis tool that merged the two registers would leave neither,
   which is what the attributes on them are for. *)
let%expect_test "the synchroniser in the generated Verilog" =
  let domain =
    Reset.synchronize
      (module Attribute)
      ~clock:(input "pixel_clock" 1)
      ~spec:{ Clock.name = "pixel"; port = "pixel_clock"; frequency_hz = 25_175_000 }
      ~locked:(input "locked" 1)
  in
  Rtl.print Verilog (Circuit.create_exn ~name:"probe" [ output "clear" domain.clear ]);
  [%expect
    {|
    module probe (
        locked,
        pixel_clock,
        clear
    );

        input locked;
        input pixel_clock;
        output clear;

        wire _10;
        wire pll_not_locked;
        wire vdd;
        (* dont_merge=1,preserve=1 *)
        reg reset_sync_0;
        (* dont_merge=1,preserve=1 *)
        reg reset_sync_1;
        wire _12;
        assign _10 = 1'b0;
        assign pll_not_locked = ~ locked;
        assign vdd = 1'b1;
        always @(posedge pixel_clock or posedge pll_not_locked) begin
            if (pll_not_locked)
                reset_sync_0 <= _10;
            else
                if (pll_not_locked)
                    reset_sync_0 <= _10;
                else
                    reset_sync_0 <= vdd;
        end
        always @(posedge pixel_clock or posedge pll_not_locked) begin
            if (pll_not_locked)
                reset_sync_1 <= _10;
            else
                if (pll_not_locked)
                    reset_sync_1 <= _10;
                else
                    reset_sync_1 <= reset_sync_0;
        end
        assign _12 = ~ reset_sync_1;
        assign clear = _12;

    endmodule
    |}]
;;

let%expect_test "how deep the chain is" =
  let depth stages =
    let domain =
      Reset.synchronize
        ~stages
        (module Attribute)
        ~clock:(input "clock" 1)
        ~spec:{ Clock.name = "pixel"; port = "pixel_clock"; frequency_hz = 25_175_000 }
        ~locked:(input "locked" 1)
    in
    Circuit.create_exn ~name:"probe" [ output "clear" domain.clear ]
    |> Circuit.signal_graph
    |> Signal_graph.filter ~f:(function
      | Signal.Type.Reg _ -> true
      | _ -> false)
    |> List.length
  in
  List.iter [ 1; 2; 4 ] ~f:(fun stages ->
    printf "%d stages: %d registers\n" stages (depth stages));
  (match depth 0 with
   | registers -> printf "0 stages: %d registers\n" registers
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    1 stages: 1 registers
    2 stages: 2 registers
    4 stages: 4 registers
    ("A reset synchroniser needs a stage" (stages 0))
    |}]
;;
