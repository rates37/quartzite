open! Base
open Quartzite

(* [Basic] defines its own [Pins], [Clocks] and [Peripherals]. These aliases keep the
   modules of this directory reachable inside it. *)
module Pin_table = Pins
module Board_clocks = Clocks
module Board_peripherals = Peripherals

let clk1 = Board_clocks.Oscillator.clk1
let clk2 = Board_clocks.Oscillator.clk2
let adc_clk = Board_clocks.Oscillator.adc

let arduino_analog n =
  if n < 0 || n > 5
  then
    raise_s
      [%message
        "The DE10-Lite's Arduino header has analogue pins A0 to A5" ~asked:(n : int)];
  Adc_intf.Channel.Input (n + 1)
;;

(* 3.3 V on A0 read 1.701 V at the ADC, a ratio of 1.94. TODO: the resistor values are
   not from a schematic, the ratio isn't confirmed. *)
let arduino_analog_divider = 2

module Basic = struct
  let name = "DE10-Lite"
  let device = "10M50DAF484C7G"

  module Device = Quartzite_max10.Device_10m50

  let clocks = Board_clocks.Oscillator.all
  let primary_clock = clk1

  module Clocks = Board_clocks

  let related_clock_groups = []
  let num_seven_segment = 6
  let seven_segment_decimal_point = true

  (* Port names come from the pin table. *)
  module Switches = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.switches).port
      let width = 10
    end)

  module Keys = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.keys).port
      let width = 2
    end)

  module Leds = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.leds).port
      let width = 10
    end)

  let seven_segment_port = "hex"
  let keys_active_low = true
  let seven_segment_active_low = true

  (* Switches and keys are mechanical, and a person reads the LEDs and displays, so there is
     no timing to analyse on any of them *)
  let sdc_constraints =
    [ Sdc.false_path_from_pins (List.concat [ Pin_table.switches; Pin_table.keys ])
    ; Sdc.false_path_to_pins (List.concat [ Pin_table.leds; Pin_table.seven_segment ])
    ]
  ;;

  (* The other pin groups (VGA, SDRAM, GPIO, Arduino, accelerometer) reach the .qsf through
     [Peripherals]. *)
  module Pins = struct
    let core =
      List.concat
        [ Pin_table.clocks
        ; Pin_table.switches
        ; Pin_table.keys
        ; Pin_table.leds
        ; Pin_table.seven_segment
        ]
    ;;
  end

  module Peripherals = Board_peripherals

  (* MAX 10 configuration settings. Configuration mode is not set here. E.g., a design
     with an initialised memory needs a mode with ERAM, and the device contributes it
     through [Device_intf.S.memory_initialisation_assignments]. *)
  let global_assignments =
    [ "ENABLE_CONFIGURATION_PINS", "OFF"; "ENABLE_BOOT_SEL_PIN", "OFF" ]
  ;;

  let raw_qsf_lines = []

  let message_policy =
    Message_policy.create
      [ Message_policy.allow
          169177
          ~because:
            "AN 447, the 3.3 V interface note. The board runs its I/O at 3.3 V, so every \
             design on it emits this"
      ; Message_policy.allow
          15714
          ~because:
            "incomplete I/O assignments: the fitter's I/O Assignment Warnings panel \
             lists every output as missing a drive strength, which the pin table does \
             not set, so every design on this board emits this"
      ]
  ;;
end

include Board.Make (Basic)

(* Module aliases. [Board.Make]'s result strengthens these modules without aliasing them,
   which loses the identity of the nested modules. E.g., [Device.Pll.t] would differ from
   [Quartzite_max10.Pll.t], and a peripheral's [I] and [O] record fields would be hidden. *)
module Device = Quartzite_max10.Device_10m50
module Clocks = Board_clocks
module Peripherals = Board_peripherals
