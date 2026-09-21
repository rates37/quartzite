(* A board and a device with everything switched off. This exists to prove the signatures
   in [src/core] are writable, and to keep them writable: if filling this in becomes
   awkward, the signature is wrong. *)

open! Core
open Hardcaml
open Quartzite

module Dummy_attribute = Attribute.Make (struct
    let block_ram = Block_ram.M9k
  end)

(* A second family through the shared altpll implementation, which is the only thing the
   device the megafunction is generated for changes. *)
module Dummy_pll = Pll.Make (struct
    let family = Family.Cyclone_iv_e

    module Attribute = Dummy_attribute
  end)

module Dummy_adc = struct
  let primitive = "altera_modular_adc"
  let num_blocks = 1
  let num_channels = 2
  let resolution_bits = 12
  let max_sample_rate_hz = 1_000_000
  let clock_range_hz = 10_000_000, 40_000_000

  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; channel : 'a [@bits 1]
      ; start : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { sample : 'a [@bits 12]
      ; channel : 'a [@bits 1]
      ; valid : 'a
      }
    [@@deriving hardcaml]
  end

  let pins = []
  let create _scope (_ : Signal.t I.t) = O.map O.port_widths ~f:Signal.zero
end

module Dummy_device = struct
  let family = Family.Max_10
  let part = "0000"
  let jtag_idcode = 0
  let block_ram = Block_ram.M9k
  let block_ram_blocks = 4
  let memory_primitive = "altsyncram"

  (* The invented part has no overview table, so it declares nothing. *)
  let capacity = Capacity.none

  (* The [`Jic] arm below is a device that loads from an external serial memory, which
     needs nothing extra to initialise a memory. *)
  let memory_initialisation_assignments = []

  module Pll = Dummy_pll
  module Attribute = Dummy_attribute

  (* DE10-lite doesn't use this, but still testing, so both arms are compiled. *)
  let configuration_image = `Jic "EPCS64"

  (* The invented package has no bank map, so [Board.Make] skips the bank check for this
     board. [Test_io_bank] covers the checked path. *)
  let pin_banks = None

  (* Packing a feature module up as a first-class module is the fiddly bit, so exercise
     it here rather than only testing the [None] case. *)
  let on_die_adc = Some (module Dummy_adc : Adc_intf.S)
  let user_flash = None
end

let dummy_clock = { Clock.name = "clk50"; port = "clk50"; frequency_hz = 50_000_000 }

module Dummy_basic = struct
  let name = "Dummy"
  let device = "0000"

  module Device = Dummy_device

  let primary_clock = dummy_clock
  let clocks = [ primary_clock ]

  module Clocks = Board_intf.No_other_clocks

  let related_clock_groups = []

  module Switches = Board_intf.Port (struct
      let name = "sw"
      let width = 1
    end)

  module Keys = Board_intf.Port (struct
      let name = "key"
      let width = 1
    end)

  module Leds = Board_intf.Port (struct
      let name = "ledr"
      let width = 1
    end)

  let num_seven_segment = 0
  let seven_segment_decimal_point = false
  let seven_segment_port = "hex"
  let keys_active_low = false
  let seven_segment_active_low = false
  let sdc_constraints = []

  module Pins = struct
    let core =
      [ Pin.scalar ~port:"clk50" ~io_standard:Lvttl_3v3 "PIN_A1" ]
      @ Pin.bus ~port:"sw" ~io_standard:Lvttl_3v3 [ "PIN_B1" ]
      @ Pin.bus ~port:"key" ~io_standard:Lvttl_3v3 [ "PIN_C1" ]
      @ Pin.bus ~port:"ledr" ~io_standard:Lvttl_3v3 [ "PIN_D1" ]
    ;;
  end

  module Peripherals = Peripheral.None

  let global_assignments = []
  let raw_qsf_lines = []

  (* The invented board has never been compiled for, so it names no message of its
     own. *)
  let message_policy = Message_policy.empty
end

module Dummy_board = Board.Make (Dummy_basic)

(* Conformance checks. Note these don't seal the modules: [Dummy_board.Pins.core] is
   still usable afterwards, and a real board keeps its peripherals' record fields
   visible. *)
module _ : Device_intf.S = Dummy_device
module _ : Board_intf.Basic = Dummy_basic
module _ : Board_intf.S = Dummy_board

let%expect_test "an absent peripheral contributes no ports" =
  let port_count (module P : Peripheral.S) =
    List.length (P.I.to_list P.I.port_names) + List.length (P.O.to_list P.O.port_names)
  in
  printf "ports: %d\n" (port_count (module Peripheral.None));
  printf "pin groups: %d\n" (List.length Peripheral.None.pin_groups);
  [%expect
    {|
    ports: 0
    pin groups: 0
    |}]
;;

let vga_pins =
  [ Pin.scalar ~port:"vga_hs" ~io_standard:Lvttl_3v3 "PIN_N3"
  ; Pin.scalar ~port:"vga_vs" ~io_standard:Lvttl_3v3 "PIN_N1"
  ]
;;

let%expect_test "derived pin lists follow the peripherals" =
  let module Board_with_vga = Board.Make (struct
      include Dummy_basic

      module Peripherals = struct
        include Peripheral.None

        let pin_groups = [ "vga", vga_pins ]
      end
    end)
  in
  let show (module B : Board_intf.S) =
    print_s
      [%message
        ""
          ~all:(List.map B.Pins.all ~f:Pin.name : string list)
          ~groups:(List.map B.Pins.groups ~f:fst : string list)]
  in
  show (module Dummy_board);
  show (module Board_with_vga);
  [%expect
    {|
    ((all (clk50 sw[0] key[0] ledr[0])) (groups (core)))
    ((all (clk50 sw[0] key[0] ledr[0] vga_hs vga_vs)) (groups (core vga)))
    |}]
;;

let%expect_test "the top level is named after [sanitised_name]" =
  let module Board = Board.Make (struct
      include Dummy_basic

      let name = "DE2-115 Rev. B"
    end)
  in
  let module Project = Project.Make (Board) in
  print_s [%message "" ~sanitised_name:Board.sanitised_name ~top_name:Project.top_name];
  [%expect
    {|
    ((sanitised_name de2_115_rev__b) (top_name de2_115_rev__b_top))
    |}]
;;

(* [Board.Make] runs the checks below over a board as soon as it is linked, so a broken
   board cannot be written down here as a module. Each check is aimed at one instead, which
   also picks which complaint to read: a board broken two ways otherwise only shows
   whichever check runs first. *)
let reject description (check : (module Board_intf.Basic) -> unit) board =
  print_endline description;
  match check board with
  | () -> print_endline "  no error raised"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

let clk10 = { Clock.name = "clk10"; port = "clk10"; frequency_hz = 10_000_000 }

let%expect_test "[clocks] must be non-empty and must contain [primary_clock]" =
  reject
    "no clocks at all"
    Board.check_clocks
    (module struct
      include Dummy_basic

      let clocks = []
    end);
  reject
    "a primary clock that is not among them"
    Board.check_clocks
    (module struct
      include Dummy_basic

      let clocks = [ clk10 ]
    end);
  [%expect
    {|
    no clocks at all
    ("Board declares no clocks" (board Dummy))
    a primary clock that is not among them
    ("Board's [primary_clock] is not one of its [clocks]" (board Dummy)
     (primary_clock ((name clk50) (port clk50) (frequency_hz 50000000)))
     (clocks (((name clk10) (port clk10) (frequency_hz 10000000)))))
    |}]
;;

(* A second oscillator, for the [Clocks] checks below. *)
let spare_clock = clk10

module Spare_clocks = struct
  type 'a t = { spare : 'a } [@@deriving sexp_of, hardcaml]

  let clocks = { spare = spare_clock }
end

module _ : Board_intf.Clocks = Spare_clocks

let%expect_test "a board's [Clocks] and its [clocks] must agree" =
  reject
    "a clock with no name a design can use"
    Board.check_named_clocks
    (module struct
      include Dummy_basic

      let clocks = [ primary_clock; spare_clock ]
    end);
  reject
    "a name for a clock the board does not have"
    Board.check_named_clocks
    (module struct
      include Dummy_basic
      module Clocks = Spare_clocks
    end);
  reject
    "the primary clock named a second time"
    Board.check_named_clocks
    (module struct
      include Dummy_basic

      module Clocks = struct
        include Spare_clocks

        let clocks = { spare = dummy_clock }
      end
    end);
  reject
    "one clock under two names, which leaves another unreachable"
    Board.check_named_clocks
    (module struct
      include Dummy_basic

      let clocks =
        [ primary_clock
        ; spare_clock
        ; { Clock.name = "clk25"; port = "clk25"; frequency_hz = 25_000_000 }
        ]
      ;;

      module Clocks = struct
        type 'a t =
          { first : 'a
          ; second : 'a
          }
        [@@deriving sexp_of, hardcaml]

        let clocks = { first = spare_clock; second = spare_clock }
      end
    end);
  [%expect
    {|
    a clock with no name a design can use
    ("Board declares a clock no design can reach" (board Dummy)
     (clock ((name clk10) (port clk10) (frequency_hz 10000000)))
     (hint
      "add a field for it to the board's [Clocks], or drop it from [clocks] along with its pin"))
    a name for a clock the board does not have
    ("Board's [Clocks] names a clock that is not one of its [clocks]"
     (board Dummy) (field spare)
     (clock ((name clk10) (port clk10) (frequency_hz 10000000)))
     (clocks (((name clk50) (port clk50) (frequency_hz 50000000)))))
    the primary clock named a second time
    ("Board's [Clocks] names the primary clock, which a design already reaches as [clock]"
     (board Dummy) (field spare)
     (clock ((name clk50) (port clk50) (frequency_hz 50000000))))
    one clock under two names, which leaves another unreachable
    ("Board's [Clocks] names the same clock twice" (board Dummy) (ports (clk10)))
    |}]
;;

let%expect_test "[related_clock_groups] must partition clocks the board has" =
  let clk25 = { Clock.name = "clk25"; port = "clk25"; frequency_hz = 25_000_000 } in
  reject
    "a group naming a clock the board does not have"
    Board.check_related_clock_groups
    (module struct
      include Dummy_basic

      let related_clock_groups = [ [ dummy_clock; clk10 ] ]
    end);
  reject
    "the same clock in two groups"
    Board.check_related_clock_groups
    (module struct
      include Dummy_basic

      let clocks = [ dummy_clock; clk10; clk25 ]
      let related_clock_groups = [ [ dummy_clock; clk10 ]; [ clk10; clk25 ] ]
    end);
  reject
    "a group of one"
    Board.check_related_clock_groups
    (module struct
      include Dummy_basic

      let clocks = [ dummy_clock; clk10 ]
      let related_clock_groups = [ [ dummy_clock ] ]
    end);
  [%expect
    {|
    a group naming a clock the board does not have
    ("Board's [related_clock_groups] names a clock that is not one of its [clocks]"
     (board Dummy) (clock ((name clk10) (port clk10) (frequency_hz 10000000)))
     (clocks (((name clk50) (port clk50) (frequency_hz 50000000)))))
    the same clock in two groups
    ("Board's [related_clock_groups] names the same clock twice" (board Dummy)
     (clocks (clk10)))
    a group of one
    ("Board declares a related clock group of fewer than two clocks, which says nothing"
     (board Dummy) (group (((name clk50) (port clk50) (frequency_hz 50000000))))
     (hint
      "a clock in no group is already analysed on its own; drop the group, or name the clock it shares a time base with"))
    |}]
;;

let%expect_test "[device] must be a part its [Device] describes" =
  reject
    "a device the device module does not describe"
    Board.check_device
    (module struct
      include Dummy_basic

      let device = "10M50DAF484C7G"
    end);
  [%expect
    {|
    a device the device module does not describe
    ("Board's [device] is not a part its [Device] describes" (board Dummy)
     (device 10M50DAF484C7G) (device_module_part 0000))
    |}]
;;

let%expect_test "the peripheral counts are checked, naming the field" =
  reject
    "a fixed peripheral with no bits"
    Board.check_counts
    (module struct
      include Dummy_basic

      module Leds = Board_intf.Port (struct
          let name = "ledr"
          let width = 0
        end)
    end);
  reject
    "a fixed peripheral of two ports"
    Board.check_counts
    (module struct
      include Dummy_basic

      module Leds = struct
        type 'a t =
          { red : 'a
          ; green : 'a
          }
        [@@deriving hardcaml]
      end
    end);
  reject
    "a negative number of displays"
    Board.check_counts
    (module struct
      include Dummy_basic

      let num_seven_segment = -1
    end);
  [%expect
    {|
    a fixed peripheral with no bits
    ("Board declares a fixed peripheral that is not one port of at least one bit"
     (board Dummy) (field Leds) (widths (0))
     (hint
      "use [Board_intf.Port] for a peripheral the board has, and [Interface.Empty] for one it lacks"))
    a fixed peripheral of two ports
    ("Board declares a fixed peripheral that is not one port of at least one bit"
     (board Dummy) (field Leds) (widths (1 1))
     (hint
      "use [Board_intf.Port] for a peripheral the board has, and [Interface.Empty] for one it lacks"))
    a negative number of displays
    ("Board declares a negative number of seven-segment displays" (board Dummy)
     (num_seven_segment -1))
    |}]
;;

let%expect_test "the RTL port names must be in the board's own pin table" =
  reject
    "a name that is not a port in the pin table"
    Board.check_port_names
    (module struct
      include Dummy_basic

      module Leds = Board_intf.Port (struct
          let name = "led"
          let width = 1
        end)
    end);
  reject
    "an empty name"
    Board.check_port_names
    (module struct
      include Dummy_basic

      let seven_segment_port = ""
    end);
  reject
    "more displays than there are hex pins"
    Board.check_port_names
    (module struct
      include Dummy_basic

      let num_seven_segment = 6

      module Pins = struct
        let core =
          Dummy_basic.Pins.core
          @ List.concat_mapi
              [ "PIN_E1"; "PIN_E2"; "PIN_E3"; "PIN_E4"; "PIN_E5" ]
              ~f:(fun index location ->
                Pin.bus
                  ~port:("hex" ^ Int.to_string index)
                  ~io_standard:Lvttl_3v3
                  [ location ])
        ;;
      end
    end);
  [%expect
    {|
    a name that is not a port in the pin table
    ("Board's RTL port name is not a port in its own pin table" (board Dummy)
     (field Leds) (port led) (pin_table_ports (clk50 key ledr sw))
     (hint "derive the name from the pin table rather than writing it twice"))
    an empty name
    ("Board declares an empty RTL port name" (board Dummy)
     (field seven_segment_port))
    more displays than there are hex pins
    ("Board has no pins for one of the seven-segment displays it declares"
     (board Dummy) (num_seven_segment 6) (seven_segment_port hex) (missing hex5))
    |}]
;;

let%expect_test "a board without switches has no switch port" =
  let module B = Board_tests.Without_switches in
  let module Generator = Rtl_generator.Make (B) in
  let module Sim = Board_sim.Make (B) in
  let names ports = String.concat ~sep:" " (List.map ports ~f:fst) in
  printf "num_switches = %d\n" B.num_switches;
  printf
    "design inputs: %s\n"
    (names Generator.User_application.I.(to_list port_names_and_widths));
  printf "top-level inputs: %s\n" (names Generator.Top.I.(to_list port_names_and_widths));
  let sim = Sim.create_simple (fun _ -> Generator.User_application.empty_output) in
  (match Sim.set_switch sim 0 true with
   | () -> print_endline "set_switch was accepted"
   | exception exn -> print_s [%sexp (exn : exn)]);
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim);
  [%expect
    {|
    num_switches = 0
    design inputs: clock clear clock_clk2 clock_adc buttons
    top-level inputs: clock_50 clock2_50 clock_adc_10 key
    ("This board has no such peripheral" (board "DE10-Lite without switches")
     (peripheral switches))
    SW                 LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]      HEX   [ ][ ][ ][ ][ ][ ]
    |}]
;;

(* [Dummy_device] has no bank map, so [Board.Make] skips the bank check for every other
   board in this file. [Test_io_bank] covers [Io_bank.check] itself; this covers a board
   reaching it. *)
let%expect_test "two supply voltages in one I/O bank are rejected" =
  let banked_board =
    (module struct
      include Dummy_basic

      module Device = struct
        include Dummy_device

        let pin_banks = Some [ "A1", "1"; "B1", "1" ]
      end
    end : Board_intf.Basic)
  in
  reject
    "a 2.5 V pin sharing a bank with a 3.3 V one"
    (fun board ->
       Board.check_io_banks
         board
         ~pins:
           [ Pin.scalar ~port:"clk50" ~io_standard:Lvttl_3v3 "PIN_A1"
           ; Pin.scalar ~port:"sw" ~io_standard:Volts_2v5 "PIN_B1"
           ])
    banked_board;
  reject
    "the same two pins at one voltage"
    (fun board ->
       Board.check_io_banks
         board
         ~pins:
           [ Pin.scalar ~port:"clk50" ~io_standard:Lvttl_3v3 "PIN_A1"
           ; Pin.scalar ~port:"sw" ~io_standard:Lvcmos_3v3 "PIN_B1"
           ])
    banked_board;
  [%expect
    {|
    a 2.5 V pin sharing a bank with a 3.3 V one
    ("Board's pin table cannot be fitted" (board Dummy)
      "I/O bank 1 has pins requiring different supply voltages\
     \n  3.3 V: clk50 (PIN_A1)\
     \n  2.5 V: sw (PIN_B1)")
    the same two pins at one voltage
      no error raised
    |}]
;;

let%expect_test "an optional device feature answers at compile time" =
  let describe = function
    | None -> "absent"
    | Some (module Adc : Adc_intf.S) ->
      Printf.sprintf
        "%s, %d channels, %d bits"
        Adc.primitive
        Adc.num_channels
        Adc.resolution_bits
  in
  print_endline (describe Dummy_board.Device.on_die_adc);
  print_endline
    (match Dummy_board.Device.user_flash with
     | None -> "absent"
     | Some (module Ufm : Ufm_intf.S) -> Ufm.primitive);
  [%expect
    {|
    altera_modular_adc, 2 channels, 12 bits
    absent
    |}]
;;

(* A peripheral with a real record interface. [Peripheral.None] isn't good enough for
   this test: its [Interface.Empty] type is concrete, so two sealed copies would compare
   equal anyway and the test would pass even if sealing were happening. This checks that a
   board's peripherals stay usable once they're filled in. *)
module Probe_vga = struct
  module I = struct
    type 'a t = { hs : 'a } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { vs : 'a } [@@deriving hardcaml]
  end

  let pin_groups = []
  let sdc_constraints = []
end

module Probe_board = Board.Make (struct
    include Dummy_basic
    module Peripherals = Probe_vga
  end)

let _peripheral_fields_stay_visible (x : Signal.t Probe_board.Peripherals.I.t) =
  x.Probe_vga.I.hs
;;

let _device_identity_survives (x : Probe_board.Device.Pll.t) : Dummy_pll.t = x

(* A peripheral that has pins, but no board has yet. Core adds nothing to a peripheral's
   port names, so the names come from the peripheral: here from [@rtlprefix] on the
   nested field, matching the "vga_" its pin table uses. *)
module Vga = struct
  module I = struct
    type 'a t =
      { hs : 'a
      ; vs : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { r : 'a [@bits 4] } [@@deriving hardcaml]
  end
end

module Vga_peripheral = struct
  module I = struct
    type 'a t = { vga : 'a Vga.I.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { vga : 'a Vga.O.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
  end

  let pin_groups =
    [ ( "vga"
      , [ Pin.scalar ~port:"vga_hs" ~io_standard:Lvttl_3v3 "PIN_N3"
        ; Pin.scalar ~port:"vga_vs" ~io_standard:Lvttl_3v3 "PIN_N1"
        ]
        @ Pin.bus
            ~port:"vga_r"
            ~io_standard:Lvttl_3v3
            [ "PIN_A9"; "PIN_B10"; "PIN_C9"; "PIN_A5" ] )
    ]
  ;;

  let sdc_constraints = []
end

module _ : Peripheral.S = Vga_peripheral

let%expect_test "a peripheral's own port names reach the RTL and the .qsf together" =
  let module Board_with_vga = Board.Make (struct
      include Dummy_basic
      module Peripherals = Vga_peripheral
    end)
  in
  let module Generator = Rtl_generator.Make (Board_with_vga) in
  List.iter
    Generator.Top.I.(to_list port_names_and_widths)
    ~f:(fun (name, width) -> printf "input  %s[%d]\n" name width);
  List.iter
    Generator.Top.O.(to_list port_names_and_widths)
    ~f:(fun (name, width) -> printf "output %s[%d]\n" name width);
  (* Check: every port has a pin and every pin has a port. Nothing declares
     the prefix twice, so only one source of truth. *)
  Board_tests.check_ports_match_pins (module Board_with_vga);
  [%expect
    {|
    input  clk50[1]
    input  sw[1]
    input  key[1]
    input  vga_hs[1]
    input  vga_vs[1]
    output ledr[1]
    output vga_r[4]
    |}]
;;

let%expect_test "a peripheral whose pins don't match its ports is caught" =
  (* Negative control. The interface says "vga_hs" and the pin table says "hs", which is
     the mistake a separate [prefix] field was meant to prevent and did not. *)
  let module Board_with_bad_vga = Board.Make (struct
      include Dummy_basic

      module Peripherals = struct
        include Vga_peripheral

        let pin_groups =
          [ ( "vga"
            , [ Pin.scalar ~port:"hs" ~io_standard:Lvttl_3v3 "PIN_N3"
              ; Pin.scalar ~port:"vs" ~io_standard:Lvttl_3v3 "PIN_N1"
              ]
              @ Pin.bus
                  ~port:"r"
                  ~io_standard:Lvttl_3v3
                  [ "PIN_A9"; "PIN_B10"; "PIN_C9"; "PIN_A5" ] )
          ]
        ;;
      end
    end)
  in
  Board_tests.check_ports_match_pins (module Board_with_bad_vga);
  [%expect
    {|
    ("Pin assigned to a port the RTL does not have" (board Dummy) (port hs)
     (pins 1))
    ("Pin assigned to a port the RTL does not have" (board Dummy) (port r)
     (pins 4))
    ("RTL port has no pin assignment" (board Dummy) (port vga_hs) (width 1))
    ("RTL port has no pin assignment" (board Dummy) (port vga_r) (width 4))
    ("RTL port has no pin assignment" (board Dummy) (port vga_vs) (width 1))
    ("Pin assigned to a port the RTL does not have" (board Dummy) (port vs)
     (pins 1))
    |}]
;;

let%expect_test "a board's message policy is checked against the toolchain's" =
  (* Negative control for [check_message_policy]. 169177 is ruled on twice, 292013 is
     allowed for every compile already, 13024 carries no reason, and the severity floor
     is not a board's to set. *)
  let module Board = Board.Make (struct
      include Dummy_basic

      let message_policy =
        Message_policy.create
          ~fail_at:Critical_warning
          [ Message_policy.allow 169177 ~because:"AN 447"
          ; Message_policy.allow 292013 ~because:"LogicLock"
          ; Message_policy.allow 169177 ~because:"AN 447 again"
          ; Message_policy.allow 13024 ~because:""
          ]
      ;;
    end)
  in
  Board_tests.check_message_policy (module Board);
  [%expect
    {|
    ("Message code ruled on twice by the board" (board Dummy) (169177))
    ("Message code already ruled on for every board" (board Dummy) (code 292013)
     (hint "drop it from the board; it is in [Message_policy.always_allowed]"))
    ("Message rule with no reason" (board Dummy) (code 13024))
    ("A board sets the severity floor" (board Dummy) (fail_at Critical_warning)
     (hint "[fail_at] belongs to the design's policy, not the board's"))
    |}]
;;
