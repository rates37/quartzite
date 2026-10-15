open! Base
open Quartzite

(* [Basic] defines its own [Pins], [Clocks] and [Peripherals]. Aliases keep the
   modules of this directory reachable inside it. *)
module Pin_table = Pins
module Board_clocks = Clocks
module Board_peripherals = Peripherals

let clk1 = Board_clocks.Oscillator.clk1
let clk2 = Board_clocks.Oscillator.clk2
let clk3 = Board_clocks.Oscillator.clk3

module Basic = struct
  let name = "DE2-115"
  let device = "EP4CE115F29C7"

  module Device = Quartzite_cyclone4.Device_ep4ce115

  let clocks = Board_clocks.Oscillator.all
  let primary_clock = clk1

  module Clocks = Board_clocks

  let related_clock_groups = []
  let num_seven_segment = 8
  let seven_segment_decimal_point = false

  (* Port names come from the pin table. *)
  module Switches = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.switches).port
      let width = 18
    end)

  module Keys = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.keys).port
      let width = 4
    end)

  module Leds = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.leds).port
      let width = 18
    end)

  let seven_segment_port = "hex"
  let keys_active_low = true
  let seven_segment_active_low = true

  (* There is no timing to analyse on switches,  keys, LEDs and displays. The green
     LEDs' false path comes from
     [Peripherals]. *)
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

  let global_assignments = []
  let raw_qsf_lines = []

  let message_policy =
    Message_policy.create
      [ Message_policy.allow
          169177
          ~because:
            "AN 447, raised for the 3.3 V pins: the three clock inputs and the 36 GPIO \
             header pins. Both are assigned whether or not a design uses them, so every \
             design on this board emits it"
      ; Message_policy.allow
          169064
          ~because:
            "the GPIO header's pins have a constant output enable wherever a design \
             leaves them floating or always drives them, and every design gets the \
             header"
      ]
  ;;
end

include Board.Make (Basic)
module Device = Quartzite_cyclone4.Device_ep4ce115
module Clocks = Board_clocks
module Peripherals = Board_peripherals
