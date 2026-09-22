open! Base
open Quartzite
module Pin_table = Pins
module Board_clocks = Clocks
module Board_peripherals = Peripherals

let clk1 = Board_clocks.Oscillator.clk1
let clk2 = Board_clocks.Oscillator.clk2
let adc_clk = Board_clocks.Oscillator.adc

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

  let sdc_constraints =
    [ Sdc.false_path_from_pins (List.concat [ Pin_table.switches; Pin_table.keys ])
    ; Sdc.false_path_to_pins (List.concat [ Pin_table.leds; Pin_table.seven_segment ])
    ]
  ;;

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
      ]
  ;;
end

include Board.Make (Basic)
module Device = Quartzite_max10.Device_10m50
module Clocks = Board_clocks
module Peripherals = Board_peripherals
