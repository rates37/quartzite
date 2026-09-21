(* de2_115.ml *)
open! Base
open Quartzite

(* [Basic] defines a nested [Pins], [Clocks] and [Peripherals]. *)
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

  (* Three separate 50 MHz crystals. Equal nominal frequency is not a shared time base
     so anything crossing between them needs a synchroniser. *)
  let related_clock_groups = []
  let num_seven_segment = 8

  (* Each hex port in the pin table has seven pins. *)
  let seven_segment_decimal_point = false

  (* Port names taken from the pin table, so renaming a port there can't leave these
     behind. *)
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

  (* The digits are hex0 to hex7 in the pin table. *)
  let seven_segment_port = "hex"

  (* Both of these pull low when active, and both get inverted before a design sees
     them. *)
  let keys_active_low = true
  let seven_segment_active_low = true

  (* Switches and keys are mechanical and the LEDs and displays are looked at by a human,
     so there is nothing to analyse on any of them. The green LEDs' false path comes from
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
            "AN 447, raised for the three 3.3 V clock inputs. The rest of the board's \
             I/O is 2.5 V, and the clocks are assigned whether or not a design reads \
             them, so every design on this board emits it"
      ]
  ;;
end

include Board.Make (Basic)

(* Re-exported as real aliases. [Board.Make]'s result signature strengthens these but
   doesn't alias them, which is enough to satisfy [Board_intf.S] but not enough to keep
   the identity of the modules nested inside: [Device.Pll.t] would stop being
   [Cyclone4.Pll.t], and the green LEDs' record fields would become invisible. *)
module Device = Quartzite_cyclone4.Device_ep4ce115
module Clocks = Board_clocks
module Peripherals = Board_peripherals
