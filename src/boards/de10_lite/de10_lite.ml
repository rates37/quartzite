(* de10_lite.ml *)
open! Base
open Quartzite

(* [Basic] defines a nested [Pins], [Clocks] and [Peripherals]. Alias them here while the
   names still mean the modules in this directory. *)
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

  (* Three separate crystals, meaning no two of them share a time base. Anything crossing
     between them needs a synchroniser. *)
  let related_clock_groups = []
  let num_seven_segment = 6

  (* Each hex port in the pin table has eight pins, the eighth being the decimal point. *)
  let seven_segment_decimal_point = true

  (* Port names taken from the pin table, so renaming a port there can't leave these
     behind. *)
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

  (* The digits are hex0 to hex5 in the pin table. *)
  let seven_segment_port = "hex"

  (* Both of these pull low when active, and both get inverted before a design sees
     them. *)
  let keys_active_low = true
  let seven_segment_active_low = true

  (* Switches and keys are mechanical and the LEDs and displays are looked at by a human,
     so there is nothing to analyse on any of them. Built from the pin table rather than
     from port names, so a change there carries into the .sdc. *)
  let sdc_constraints =
    [ Sdc.false_path_from_pins (List.concat [ Pin_table.switches; Pin_table.keys ])
    ; Sdc.false_path_to_pins (List.concat [ Pin_table.leds; Pin_table.seven_segment ])
    ]
  ;;

  module Pins = struct
    (* The other groups in [Pin_table] (VGA, SDRAM, GPIO, Arduino, accelerometer) are
       peripherals, and they reach the .qsf once those peripherals are not
       [Peripheral.None]. *)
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

  (* MAX 10 configuration settings. The configuration mode itself is not here: a design
     with initialised memory needs a mode with ERAM, and the device contributes that
     through [Device_intf.S.memory_initialisation_assignments] when a memory is used. *)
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

(* Re-exported as real aliases. [Board.Make]'s result signature strengthens these but
   doesn't alias them, which is enough to satisfy [Board_intf.S] but not enough to keep
   the identity of the modules nested inside: [Device.Pll.t] would stop being
   [Max10.Pll.t], and a peripheral's [I] and [O] record fields would become invisible. *)
module Device = Quartzite_max10.Device_10m50
module Clocks = Board_clocks
module Peripherals = Board_peripherals
