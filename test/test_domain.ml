open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)

let fast = Board.primary_clock
let slow = { Board.primary_clock with name = "pll_clk0"; frequency_hz = 25_000_000 }

let%expect_test "a span comes to a different number of cycles on each domain" =
  let domain spec = Domain.create ~clock:(input "clock" 1) ~clear:gnd ~spec in
  let span = Time_ns.Span.of_us 10.0 in
  List.iter [ fast; slow ] ~f:(fun spec ->
    printf "%-8s %d cycles\n" spec.name (Domain.cycles_of_span_exn (domain spec) span));
  [%expect
    {|
    clk50    500 cycles
    pll_clk0 250 cycles
    |}]
;;

let high_on build =
  let clock = input "clock" 1 in
  let clear = input "clear" 1 in
  let sim =
    Cyclesim.create
      (Circuit.create_exn ~name:"probe" [ output "q" (build ~clock ~clear) ])
  in
  let q = Cyclesim.out_port ~clock_edge:Before sim "q" in
  let clear_port = Cyclesim.in_port sim "clear" in
  clear_port := Bits.vdd;
  Cyclesim.cycle sim;
  clear_port := Bits.gnd;
  let seen = ref [] in
  for cycle = 1 to 120 do
    Cyclesim.cycle sim;
    if Bits.to_int !q = 1 then seen := cycle :: !seen
  done;
  List.rev !seen
;;

let show name cycles = print_s [%message name ~ticks:(cycles : int list)]

let%expect_test "a 1 MHz strobe counts in cycles of the clock its domain names" =
  List.iter [ fast; slow ] ~f:(fun spec ->
    show
      spec.name
      (high_on (fun ~clock ~clear ->
         Utilities.With_domain.strobe_hz
           ~domain:(Domain.create ~clock ~clear ~spec)
           ~hz:1_000_000.)));
  [%expect
    {|
    (clk50 (ticks (50 100)))
    (pll_clk0 (ticks (25 50 75 100)))
    |}]
;;

module Split = struct
  [@@@alert "-deprecated"]

  let strobe_hz = Utilities.strobe_hz
end

let%expect_test "the deprecated split form still strobes at the same rate" =
  show
    "split"
    (high_on (fun ~clock ~clear ->
       Split.strobe_hz ~clock_spec:slow ~clock ~clear ~hz:1_000_000.));
  [%expect {| (split (ticks (25 50 75 100))) |}]
;;
