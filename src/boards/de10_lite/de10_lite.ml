(* de10_lite.ml *)
open! Base
open Quartzite

(* [Basic] defines a nested [Pins], and [Board.Make]'s result brings in a [Peripherals].
   Alias them here while the names still mean the modules in this directory. *)
module Pin_table = Pins
module Board_peripherals = Peripherals

(* Port names are Intel's, lowercased; see the header of [Pins]. Note the DE10-Lite user
   manual/conventions call these MAX10_CLK1_50, MAX10_CLK2_50 and ADC_CLK_10 instead. *)
let clk1 = { Clock.name = "clk50"; port = "clock_50"; frequency_hz = 50_000_000 }
let clk2 = { Clock.name = "clk50_2"; port = "clock2_50"; frequency_hz = 50_000_000 }
let adc_clk = { Clock.name = "adc_clk"; port = "clock_adc_10"; frequency_hz = 10_000_000 }

module Basic = struct
  let name = "DE10-Lite"
  let device = "10M50DAF484C7G"

  module Device = Quartzite_max10.Device_10m50

  let clocks = [ clk1; clk2; adc_clk ]
  let primary_clock = clk1
  let num_switches = 10
  let num_keys = 2
  let num_leds = 10
  let num_seven_segment = 6

  (* Taken from the pin table, so renaming a port there can't leave these behind. *)
  let switches_port = (List.hd_exn Pin_table.switches).port
  let keys_port = (List.hd_exn Pin_table.keys).port
  let leds_port = (List.hd_exn Pin_table.leds).port

  (* The digits are hex0 to hex5 in the pin table. *)
  let seven_segment_port = "hex"

  (* Both of these pull low when active, and both get inverted before a design sees
     them. *)
  let keys_active_low = true
  let seven_segment_active_low = true

  (* Built from the pin table *)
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

  (* MAX 10 configuration settings. *)
  let extra_global_assignments =
    [ {|set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"|}
    ; "set_global_assignment -name ENABLE_CONFIGURATION_PINS OFF"
    ; "set_global_assignment -name ENABLE_BOOT_SEL_PIN OFF"
    ]
  ;;

  let reference_qsf =
    Some "Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/DE10_Lite_Computer.qsf"
  ;;
end

include Board.Make (Basic)

(* Re-exported as real aliases. [Board.Make]'s result signature strengthens these but
   doesn't alias them, which is enough to satisfy [Board_intf.S] but not enough to keep
   the identity of the modules nested inside: [Device.Pll.t] would stop being
   [Max10.Pll.t], and a peripheral's [I] and [O] record fields would become invisible. *)
module Device = Quartzite_max10.Device_10m50
module Peripherals = Board_peripherals
