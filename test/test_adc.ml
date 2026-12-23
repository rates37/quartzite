open! Core
open Hardcaml
open Quartzite
module Adc = Quartzite_de10_lite.De10_lite.Device.Adc

(* Runs [f] on every 12-bit code in one simulation and returns each output. *)
let over_every_code f =
  let code = Signal.input "code" Adc.resolution_bits in
  let circuit = Circuit.create_exn ~name:"convert" [ Signal.output "out" (f code) ] in
  let sim = Cyclesim.create circuit in
  let input = Cyclesim.in_port sim "code" in
  let output = Cyclesim.out_port sim "out" in
  List.init 4096 ~f:(fun value ->
    input := Bits.of_int ~width:Adc.resolution_bits value;
    Cyclesim.cycle sim;
    value, !output)
;;

let%expect_test "the temperature table, at its ends and between entries" =
  List.iter [ 4095; 3798; 3797; 3727; 3726; 3688; 3431; 3430; 0 ] ~f:(fun code ->
    printf "code %4d -> %4d C\n" code (Adc.celsius_of_code code));
  [%expect
    {|
    code 4095 ->  -40 C
    code 3798 ->  -40 C
    code 3797 ->  -40 C
    code 3727 ->    0 C
    code 3726 ->    0 C
    code 3688 ->   20 C
    code 3431 ->  125 C
    code 3430 ->  125 C
    code    0 ->  125 C
    |}]
;;

let%expect_test "[to_celsius] agrees with [celsius_of_code] on every code" =
  let wrong =
    List.filter (over_every_code Adc.to_celsius) ~f:(fun (code, celsius) ->
      Bits.to_sint celsius <> Adc.celsius_of_code code)
  in
  print_s [%message "" ~wrong:(List.length wrong : int)];
  [%expect {| (wrong 0) |}]
;;

let%expect_test "[to_millivolts] is code * 2500 / 4096 on every code" =
  let results = over_every_code Adc.to_millivolts in
  let wrong =
    List.count results ~f:(fun (code, millivolts) ->
      Bits.to_int millivolts <> code * Adc.reference_millivolts / 4096)
  in
  let at code = Bits.to_int (List.Assoc.find_exn results code ~equal:Int.equal) in
  print_s
    [%message
      ""
        ~(wrong : int)
        ~zero:(at 0 : int)
        ~half:(at 2048 : int)
        ~full_scale:(at 4095 : int)];
  [%expect {| ((wrong 0) (zero 0) (half 1250) (full_scale 2499)) |}]
;;

let%expect_test "channel numbers, and an input the block does not have" =
  List.iter
    [ Adc_intf.Channel.Input 1; Input 6; Input 8; Temperature_sensor ]
    ~f:(fun channel ->
      print_s
        [%message
          "" ~_:(channel : Adc_intf.Channel.t) ~number:(Adc.channel_number channel : int)]);
  (match Adc.channel_number (Input 9) with
   | number -> print_s [%message "Unexpectedly numbered" (number : int)]
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ((Input 1) (number 1))
    ((Input 6) (number 6))
    ((Input 8) (number 8))
    (Temperature_sensor (number 17))
    ("This ADC has no such input" (input 9) (part 10M50)
     (inputs (1 2 3 4 5 6 7 8)))
    |}]
;;

let fifty_mhz = { Clock.name = "clk"; port = "clk"; frequency_hz = 50_000_000 }
let ten_mhz = { Clock.name = "adc_clk"; port = "adc_clk"; frequency_hz = 10_000_000 }

let%expect_test "[scan] in simulation holds the latest code of each channel" =
  let scope = Scope.create ~flatten_design:true () in
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain = Domain.create ~clock ~clear ~spec:fifty_mhz in
  let adc_clock = Domain.create ~clock ~clear ~spec:ten_mhz in
  let samples =
    Adc.scan
      scope
      ~device:"10M50DAF484C7G"
      ~domain
      ~adc_clock
      ~stimulus:[ Input 1, [ 100; 200; 300 ]; Temperature_sensor, [ 3688 ] ]
      ~channels:[ Input 1; Temperature_sensor; Input 2 ]
  in
  let outputs =
    List.concat_mapi samples ~f:(fun index (sample : Signal.t With_valid.t) ->
      [ Signal.output (sprintf "valid%d" index) sample.valid
      ; Signal.output (sprintf "value%d" index) sample.value
      ])
  in
  let sim = Cyclesim.create (Circuit.create_exn ~name:"scan" outputs) in
  let show cycle =
    let read name = Bits.to_int !(Cyclesim.out_port sim name) in
    printf
      "cycle %4d:%s\n"
      cycle
      (String.concat
         (List.init 3 ~f:(fun index ->
            if read (sprintf "valid%d" index) = 1
            then sprintf " %5d" (read (sprintf "value%d" index))
            else "     -")))
  in
  List.iter (List.range 0 401) ~f:(fun cycle ->
    if cycle % 50 = 0 then show cycle;
    Cyclesim.cycle sim);
  [%expect
    {|
    cycle    0:     -     -     -
    cycle   50:     -     -     -
    cycle  100:   100     -     -
    cycle  150:   100  3688     -
    cycle  200:   100  3688     0
    cycle  250:   200  3688     0
    cycle  300:   200  3688     0
    cycle  350:   200  3688     0
    cycle  400:   300  3688     0
    |}]
;;

let%expect_test "a clock the PLL cannot turn into 10 MHz exactly is refused" =
  let scope = Scope.create ~flatten_design:true () in
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain = Domain.create ~clock ~clear ~spec:fifty_mhz in
  let adc_clock =
    Domain.create ~clock ~clear ~spec:{ ten_mhz with frequency_hz = 33_333_333 }
  in
  (match
     Adc.create
       scope
       ~device:"10M50DAF484C7G"
       ~domain
       ~adc_clock
       { Adc.I.channel = Signal.zero Adc.channel_bits; start = Signal.gnd }
   with
   | _ -> print_endline "Unexpectedly built an ADC"
   | exception exn ->
     (match Exn.sexp_of_t exn with
      | List (message :: _) -> print_s message
      | sexp -> print_s sexp));
  [%expect {| "The ADC's PLL cannot make the converter clock from this clock" |}]
;;
