open! Base
open Hardcaml
open Signal

module Max10_pll = Pll
open Quartzite

(* The MAX 10 on-die ADC through the Modular ADC IP (altera_modular_adc) in its "ADC
   control core only" variant (command stream in, response stream out, no sequencer
   and no sample store).

   A 12-bit successive-approximation converter. The 10M50 has two blocks. [create]
   drives the first. *)
let primitive = "altera_modular_adc"
let resolution_bits = 12
let max_sample_rate_hz = 1_000_000

(* The converter's own clock. It must come from counter C0 of PLL1 or PLL3, and the IP's
   "ADC Input Clock" (clkdiv 2) says 10 MHz. With a sample rate of 1 MHz that is the
   setting this file generates. *)
let converter_clock_hz = 10_000_000

(* The internal reference of a dual-supply part (int_vref_nonvr in the IP), selected with
   refsel 1. 2500 / 4096 is 625 / 1024, so [to_millivolts] is exact. *)
let reference_millivolts = 2500

(* The control core's software channel numbers: 0 is the dedicated ANAIN pin, 1 to 8 are
   ADC1IN1 to ADC1IN8, and 17 is the temperature sensor (chsel 5'b10001 in
   altera_modular_adc_control_fsm.v). *)
let temperature_channel = 17
let channel_bits = 5

(* Intel's table of temperature against code, from temperature_to_code in
   ip/altera/altera_modular_adc/top/altera_modular_adc_hw.tcl. One entry per
   degree from -40 to 125 Celsius. The code falls as the temperature rises. *)
let temperature_codes =
  [ 3798
  ; 3796
  ; 3795
  ; 3793
  ; 3792
  ; 3790
  ; 3788
  ; 3786
  ; 3785
  ; 3782
  ; 3781
  ; 3780
  ; 3779
  ; 3777
  ; 3775
  ; 3773
  ; 3771
  ; 3770
  ; 3768
  ; 3766
  ; 3765
  ; 3764
  ; 3762
  ; 3759
  ; 3756
  ; 3754
  ; 3752
  ; 3751
  ; 3750
  ; 3748
  ; 3746
  ; 3744
  ; 3742
  ; 3740
  ; 3738
  ; 3736
  ; 3733
  ; 3732
  ; 3731
  ; 3730
  ; 3727
  ; 3725
  ; 3721
  ; 3720
  ; 3719
  ; 3717
  ; 3715
  ; 3713
  ; 3711
  ; 3709
  ; 3707
  ; 3704
  ; 3703
  ; 3702
  ; 3700
  ; 3699
  ; 3698
  ; 3697
  ; 3696
  ; 3695
  ; 3688
  ; 3684
  ; 3682
  ; 3680
  ; 3678
  ; 3677
  ; 3676
  ; 3673
  ; 3670
  ; 3667
  ; 3666
  ; 3664
  ; 3662
  ; 3660
  ; 3658
  ; 3656
  ; 3654
  ; 3651
  ; 3648
  ; 3645
  ; 3643
  ; 3642
  ; 3641
  ; 3640
  ; 3638
  ; 3636
  ; 3634
  ; 3632
  ; 3630
  ; 3628
  ; 3625
  ; 3622
  ; 3619
  ; 3616
  ; 3613
  ; 3610
  ; 3607
  ; 3604
  ; 3601
  ; 3598
  ; 3595
  ; 3594
  ; 3593
  ; 3592
  ; 3591
  ; 3590
  ; 3589
  ; 3585
  ; 3582
  ; 3579
  ; 3576
  ; 3573
  ; 3570
  ; 3567
  ; 3564
  ; 3561
  ; 3558
  ; 3555
  ; 3552
  ; 3551
  ; 3550
  ; 3549
  ; 3548
  ; 3547
  ; 3546
  ; 3542
  ; 3538
  ; 3534
  ; 3530
  ; 3526
  ; 3525
  ; 3524
  ; 3522
  ; 3519
  ; 3516
  ; 3513
  ; 3510
  ; 3507
  ; 3504
  ; 3501
  ; 3500
  ; 3498
  ; 3496
  ; 3494
  ; 3492
  ; 3490
  ; 3489
  ; 3486
  ; 3483
  ; 3480
  ; 3477
  ; 3474
  ; 3471
  ; 3468
  ; 3465
  ; 3461
  ; 3460
  ; 3459
  ; 3456
  ; 3451
  ; 3450
  ; 3449
  ; 3445
  ; 3440
  ; 3432
  ; 3431
  ]
;;

let coldest_celsius = -40

(* The warmest temperature whose code is at or above [code]: -40 plus the count of later
   entries that are. *)
let celsius_of_code code =
  coldest_celsius
  + List.count (List.tl_exn temperature_codes) ~f:(fun entry -> entry >= code)
;;

let to_celsius sample =
  let count =
    List.map (List.tl_exn temperature_codes) ~f:(fun entry ->
      uresize (of_int ~width:(width sample) entry >=: sample) 8)
    |> List.reduce_balanced_exn ~f:( +: )
  in
  count -:. -coldest_celsius
;;

let to_millivolts sample =
  let millivolts_bits = Int.ceil_log2 (reference_millivolts + 1) in
  let scaled = uresize sample (resolution_bits + 10) *: of_int ~width:10 625 in
  uresize (srl scaled 10) millivolts_bits
;;

(* [mux] needs two or more inputs. *)
let select_one index = function
  | [ only ] -> only
  | values -> mux index values
;;

(* Seen on a compile of the voltmeter example for the DE10-Lite, Quartus Lite 18.1. *)
let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "objects assigned and never read in the generated ADC control core \
           (altera_modular_adc_control_fsm.v), and the constant wires Hardcaml leaves \
           for its unused outputs"
    ; Message_policy.allow
        10273
        ~because:"a value extended with x in altera_modular_adc_control_fsm.v"
    ; Message_policy.allow
        15058
        ~because:
          "the ADC's PLL output drives the converter's dedicated clock input, which \
           Quartus counts as an output pin, so it reports the output as not compensated"
    ; Message_policy.allow
        16248
        ~because:
          "the board places I/O pins near the ADC's analogue inputs, e.g., the \
           DE10-Lite's VGA_HS, VGA_VS and its ADC oscillator, and a design cannot move \
           them"
    ]
;;

module Ports = struct
  module I = struct
    type 'a t =
      { clk_clk : 'a
      ; reset_reset_n : 'a
      ; adc_pll_clock_clk : 'a
      ; adc_pll_locked_export : 'a
      ; command_valid : 'a
      ; command_channel : 'a [@bits 5]
      ; command_startofpacket : 'a
      ; command_endofpacket : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { command_ready : 'a
      ; response_valid : 'a
      ; response_channel : 'a [@bits 5]
      ; response_data : 'a [@bits 12]
      ; response_startofpacket : 'a
      ; response_endofpacket : 'a
      }
    [@@deriving hardcaml]
  end
end

let entity = "adc_core"

(* Saved by qsys-script from a system holding a clock source and an altera_modular_adc
   with CORE_VAR 3, then cut to the parameters that differ from the IP's defaults and the
   device ones. Every input of the block and the temperature sensor are enabled since
   the channel is chosen at run time. *)
let qsys ~device ~clock_hz ~inputs =
  let speed_grade = Jtag_master.speed_grade device in
  let use_channels =
    List.map inputs ~f:(fun input ->
      Printf.sprintf {|  <parameter name="use_ch%d" value="true" />|} input)
    |> String.concat ~sep:"\n"
  in
  [%string
    {|<?xml version="1.0" encoding="UTF-8"?>
<system name="$${FILENAME}">
 <component name="$${FILENAME}" displayName="$${FILENAME}" version="1.0" description="" tags="" categories="" />
 <parameter name="device" value="%{device}" />
 <parameter name="deviceFamily" value="MAX 10" />
 <parameter name="deviceSpeedGrade" value="%{speed_grade}" />
 <parameter name="fabricMode" value="QSYS" />
 <parameter name="hdlLanguage" value="VERILOG" />
 <interface name="adc_pll_clock" internal="adc.adc_pll_clock" type="clock" dir="end" />
 <interface name="adc_pll_locked" internal="adc.adc_pll_locked" type="conduit" dir="end" />
 <interface name="clk" internal="clk.clk_in" type="clock" dir="end" />
 <interface name="command" internal="adc.command" type="avalon_streaming" dir="end" />
 <interface name="reset" internal="clk.clk_in_reset" type="reset" dir="end" />
 <interface name="response" internal="adc.response" type="avalon_streaming" dir="start" />
 <module name="adc" kind="altera_modular_adc" version="18.1" enabled="1">
  <parameter name="AUTO_DEVICE_SPEEDGRADE" value="%{speed_grade}" />
  <parameter name="CLOCK_FREQ" value="%{clock_hz#Int}" />
  <parameter name="CORE_VAR" value="3" />
  <parameter name="DEVICE_PART" value="%{device}" />
  <parameter name="FAMILY" value="MAX 10" />
  <parameter name="clkdiv" value="2" />
  <parameter name="refsel" value="1" />
  <parameter name="sample_rate" value="0" />
%{use_channels}
  <parameter name="use_tsd" value="true" />
 </module>
 <module name="clk" kind="clock_source" version="18.1" enabled="1">
  <parameter name="clockFrequency" value="%{clock_hz#Int}" />
  <parameter name="clockFrequencyKnown" value="true" />
  <parameter name="inputClockFrequency" value="0" />
  <parameter name="resetSynchronousEdges" value="NONE" />
 </module>
 <connection kind="clock" version="18.1" start="clk.clk" end="adc.clock" />
 <connection kind="reset" version="18.1" start="clk.clk_reset" end="adc.reset_sink" />
</system>
|}]
;;

module Make (P : sig
    val part : Part.t
  end) =
struct
  let primitive = primitive
  let resolution_bits = resolution_bits
  let max_sample_rate_hz = max_sample_rate_hz
  let reference_millivolts = reference_millivolts
  let channel_bits = channel_bits
  let num_blocks = P.part.adc_blocks

  (* Channel 0 (the dedicated ANAIN pin) is left out. A board that wires it would add it
     here. *)
  let inputs = List.range 1 P.part.adc_channels_per_block

  let channel_number : Adc_intf.Channel.t -> int = function
    | Temperature_sensor -> temperature_channel
    | Input input ->
      if List.mem inputs input ~equal:Int.equal
      then input
      else
        raise_s
          [%message
            "This ADC has no such input"
              (input : int)
              ~part:(P.part.name : string)
              ~(inputs : int list)]
  ;;

  let to_millivolts = to_millivolts
  let to_celsius = to_celsius
  let celsius_of_code = celsius_of_code
  let message_policy = message_policy

  module I = struct
    type 'a t =
      { channel : 'a [@bits channel_bits]
      ; start : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { ready : 'a
      ; sample : 'a [@bits resolution_bits]
      ; channel : 'a [@bits channel_bits]
      ; valid : 'a
      }
    [@@deriving hardcaml]
  end

  let converter_pll ~(adc_clock : Domain.t) =
    match
      Max10_pll.Config.create
        ~tolerance_ppm:0
        ~input:adc_clock.spec
        ~outputs:[ Max10_pll.Output.create ~frequency_hz:converter_clock_hz () ]
        ()
    with
    | Ok config -> config
    | Error error ->
      raise_s
        [%message
          "The ADC's PLL cannot make the converter clock from this clock"
            ~clock:(adc_clock.spec : Clock.t)
            ~needs_hz:(converter_clock_hz : int)
            (error : Error.t)
            ~hint:
              "pass the board's ADC oscillator, e.g., the DE10-Lite's 10 MHz ADC_CLK_10"]
  ;;

  (* Cycles of [domain] per conversion at [max_sample_rate_hz] (min 1). *)
  let conversion_cycles (domain : Domain.t) =
    Int.max 1 (domain.spec.frequency_hz / max_sample_rate_hz)
  ;;

  (* A stand-in for the IP in a flattened scope, with its handshake: the control core
     takes a command held on [command_valid] and raises [command_ready] for one cycle
     with the response, [conversion_cycles] later (load_cmd_ready is putresp_s in
     altera_modular_adc_control_fsm.v). It never raises [command_ready] ahead of a
     command. The response is the next code of that channel's stimulus. *)
  let model ~stimulus ~domain (ports : Signal.t Ports.I.t) : Signal.t Ports.O.t =
    let spec = Domain.reg_spec domain in
    let cycles = conversion_cycles domain in
    let count_bits = Int.ceil_log2 (cycles + 1) in
    let busy = Always.Variable.reg spec ~width:1 in
    let remaining = Always.Variable.reg spec ~width:count_bits in
    let channel = Always.Variable.reg spec ~width:channel_bits in
    let accept = ~:(busy.value) &: ports.adc_pll_locked_export &: ports.command_valid in
    let finish = busy.value &: (remaining.value ==:. 0) in
    let codes_for (channel_value, codes) =
      let codes = if List.is_empty codes then [ 0 ] else codes in
      let index_bits = Int.max 1 (Int.ceil_log2 (List.length codes)) in
      let is_this = channel.value ==:. channel_number channel_value in
      let index =
        reg_fb spec ~width:index_bits ~f:(fun index ->
          mux2
            (finish &: is_this)
            (mux2 (index ==:. List.length codes - 1) (zero index_bits) (index +:. 1))
            index)
      in
      ( is_this
      , select_one
          index
          (List.map codes ~f:(fun code -> of_int ~width:resolution_bits code)) )
    in
    let code =
      List.fold
        (List.map stimulus ~f:codes_for)
        ~init:(zero resolution_bits)
        ~f:(fun otherwise (is_this, code) -> mux2 is_this code otherwise)
    in
    Always.(
      compile
        [ if_
            accept
            [ busy <-- vdd
            ; remaining <-- of_int ~width:count_bits (cycles - 1)
            ; channel <-- ports.command_channel
            ]
            [ if_ finish [ busy <-- gnd ] [ remaining <-- remaining.value -:. 1 ] ]
        ]);
    { command_ready = finish
    ; response_valid = finish
    ; response_channel = channel.value
    ; response_data = code
    ; response_startofpacket = finish
    ; response_endofpacket = finish
    }
  ;;

  let create
        ?(instance = "adc")
        ?(stimulus = [])
        scope
        ~device
        ~(domain : Domain.t)
        ~adc_clock
        (i : Signal.t I.t)
    =
    let config = converter_pll ~adc_clock in
    let pll =
      Max10_pll.create
        ~instance:(instance ^ "_pll")
        scope
        config
        ~clock:adc_clock.clock
        ~areset:gnd
    in
    let module Instance = External_rtl.Make (struct
        let entity = entity

        let sources =
          [ External_rtl.Source.generated
              ~name:(entity ^ ".qsys")
              ~contents:(qsys ~device ~clock_hz:domain.spec.frequency_hz ~inputs)
          ]
        ;;

        module I = Ports.I
        module O = Ports.O
      end)
    in
    (* The core consumes a command only while [command_valid] is held, so [start] latches
       the channel and holds the command until the core's [command_ready]. *)
    let spec = Domain.reg_spec domain in
    let command_ready = wire 1 in
    let pending =
      reg_fb spec ~width:1 ~f:(fun pending -> mux2 command_ready gnd (pending |: i.start))
    in
    let channel = reg spec ~enable:(i.start &: ~:pending) i.channel in
    let o =
      Instance.create
        ~instance
        ~simulation_model:(model ~stimulus ~domain)
        scope
        { Ports.I.clk_clk = domain.clock
        ; reset_reset_n = ~:(domain.clear)
        ; adc_pll_clock_clk = (List.hd_exn pll.domains).clock
        ; adc_pll_locked_export = pll.locked
        ; command_valid = pending
        ; command_channel = channel
        ; command_startofpacket = pending
        ; command_endofpacket = pending
        }
    in
    command_ready <== o.command_ready;
    { O.ready = ~:pending
    ; sample = o.response_data
    ; channel = o.response_channel
    ; valid = o.response_valid
    }
  ;;

  let scan ?instance ?stimulus scope ~device ~(domain : Domain.t) ~adc_clock ~channels =
    if List.is_empty channels
    then raise_s [%message "[Adc.scan] needs at least one channel"];
    let spec = Domain.reg_spec domain in
    let count = List.length channels in
    let index_bits = Int.max 1 (Int.ceil_log2 count) in
    let ready = wire 1 in
    let start = ready in
    let index =
      reg_fb spec ~width:index_bits ~f:(fun index ->
        mux2 start (mux2 (index ==:. count - 1) (zero index_bits) (index +:. 1)) index)
    in
    let numbers =
      List.map channels ~f:(fun channel ->
        of_int ~width:channel_bits (channel_number channel))
    in
    let o =
      create
        ?instance
        ?stimulus
        scope
        ~device
        ~domain
        ~adc_clock
        { I.channel = select_one index numbers; start }
    in
    ready <== o.ready;
    List.map numbers ~f:(fun number ->
      let this = o.valid &: (o.channel ==: number) in
      { With_valid.valid = reg spec ~enable:this vdd
      ; value = reg spec ~enable:this o.sample
      })
  ;;
end
