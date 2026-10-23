open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Gpio = Quartzite_de10_lite.Peripherals.Gpio
module Board = Design.Make (De10_lite)

let print_exn f =
  match f () with
  | () -> print_endline "no error"
  | exception exn -> print_s (Exn.sexp_of_t exn)
;;

let%expect_test "the header's ports, named after its pins" =
  printf "pad %s, %d pins\n" Gpio.pad Gpio.num_pins;
  List.iter
    (Gpio.I.(to_list port_names_and_widths) @ Gpio.O.(to_list port_names_and_widths))
    ~f:(fun (name, width) -> printf "%s[%d]\n" name width);
  print_s [%sexp (Gpio.tristate_ports : Tristate_wrapper.Port.t list)];
  [%expect
    {|
    pad gpio, 36 pins
    gpio_i[36]
    gpio_o[36]
    gpio_oe[36]
    (((pad gpio) (width 36) (input gpio_i) (output gpio_o)
      (output_enable gpio_oe)))
    |}]
;;

let%expect_test "a pin off the end of the header" =
  print_exn (fun () -> ignore (Gpio.Pin.of_index 36 : Gpio.Pin.t));
  print_exn (fun () -> ignore (Gpio.Pin.of_index (-1) : Gpio.Pin.t));
  [%expect
    {|
    ("No such pin on this header" (index 36) (pad gpio) (available 36))
    ("No such pin on this header" (index -1) (pad gpio) (available 36))
    |}]
;;

let%expect_test "pins pulled up by name" =
  let (), build_inputs =
    Build_inputs.collect (fun () -> Gpio.weak_pull_up (Gpio.Pin.of_index 7))
  in
  List.iter (Build_inputs.instance_assignments build_inputs) ~f:(fun assignment ->
    print_endline (Build_inputs.Instance_assignment.to_qsf_line assignment));
  [%expect {| set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to gpio[7] |}]
;;

(* Drives pin 2 from switch 0 and pin 5 from switch 1, then lets pin 2 go again with
   switch 2 up. *)
let three_pins (i : Signal.t Board.I.t) =
  let open Signal in
  let pin = Gpio.Pin.of_index in
  let driven =
    Gpio.tristated
    |> fun o ->
    Gpio.drive o (pin 2) i.switches.:(0)
    |> fun o ->
    Gpio.drive o (pin 5) i.switches.:(1)
    |> fun o ->
    let released = Gpio.set_input o (pin 2) in
    Gpio.O.Of_signal.mux2 i.switches.:(2) released o
  in
  Board.empty_output |> Board.O.update_peripherals ~f:(fun p -> { p with gpio = driven })
;;

let%expect_test "[drive] and [set_input] touch only the pin named" =
  let sim = Board.Sim.create_simple three_pins in
  Board.Sim.release_reset sim;
  let show switches =
    Board.Sim.set_switches sim switches;
    Board.Sim.cycles sim 1;
    let o = (Board.Sim.Physical.peripheral_outputs sim).gpio in
    printf
      "sw=%s  o=%s  oe=%s\n"
      (Bits.to_bstr (Bits.of_int ~width:3 switches))
      (Bits.to_bstr (Bits.select !(o.o) 7 0))
      (Bits.to_bstr (Bits.select !(o.oe) 7 0))
  in
  List.iter [ 0b000; 0b011; 0b111 ] ~f:show;
  [%expect
    {|
    sw=000  o=00000000  oe=00100100
    sw=011  o=00100100  oe=00100100
    sw=111  o=00100100  oe=00100000
    |}]
;;

let%expect_test "the simulated header: what each pin reads" =
  let pin = Gpio.Pin.of_index in
  let o = { Gpio.O.o = ref (Bits.zero 36); oe = ref (Bits.zero 36) } in
  let i = { Gpio.I.i = ref (Bits.zero 36) } in
  let set_bit port index level =
    port
    := Bits.concat_lsb
         (List.mapi (Bits.bits_lsb !port) ~f:(fun bit value ->
            if bit = index then Bits.of_bool level else value))
  in
  let fpga_drives index level =
    set_bit o.o index level;
    set_bit o.oe index true
  in
  let show what header =
    Gpio.Sim.model header o i;
    printf "%-32s %s\n" what (Bits.to_bstr (Bits.select !(i.i) 5 0))
  in
  let header = Gpio.Sim.create () in
  show "nothing connected" header;
  show "undriven reads 1 when asked" (Gpio.Sim.create ~undriven:true ());
  Gpio.Sim.drive header (pin 4) (Some true);
  show "pin 4 driven from outside" header;
  fpga_drives 0 true;
  show "FPGA drives pin 0" header;
  Gpio.Sim.jumper header (pin 0) (pin 3);
  show "jumper from pin 0 to pin 3" header;
  Gpio.Sim.jumper header (pin 3) (pin 4);
  show "and pin 3 to pin 4, also high" header;
  Gpio.Sim.drive header (pin 4) (Some false);
  print_exn (fun () -> show "pin 4 now driven low" header);
  [%expect
    {|
    nothing connected                000000
    undriven reads 1 when asked      111111
    pin 4 driven from outside        010000
    FPGA drives pin 0                010001
    jumper from pin 0 to pin 3       011001
    and pin 3 to pin 4, also high    011001
    ("Two drivers on connected GPIO pins disagree, which shorts two outputs"
     (pad gpio) (drivers (("FPGA on pin 0" true) ("outside on pin 4" false))))
    |}]
;;

(* A top level with a clock, a 4-bit switch bus, a 4-bit pad, a 1-bit pad and an LED. *)
let small_wrapper ?(tristates_width = 4) ?instances ?core_ports ~read ~output_enable () =
  Tristate_wrapper.create
    ?instances
    ?core_ports
    ~name:"top_pads"
    ~core:"top"
    ~inputs:[ "clock", 1; "sw", 4; "bus_i", 4; "line_i", 1 ]
    ~outputs:
      [ "led", 1; "bus_o", 4; "bus_oe", tristates_width; "line_o", 1; "line_oe", 1 ]
    ~tristates:
      [ { pad = "bus"
        ; width = 4
        ; input = "bus_i"
        ; output = "bus_o"
        ; output_enable = "bus_oe"
        }
      ; { pad = "line"
        ; width = 1
        ; input = "line_i"
        ; output = "line_o"
        ; output_enable = "line_oe"
        }
      ]
    ~pins:[]
    ~read
    ~output_enable
    ()
;;

let show_wrapper wrapper =
  print_string (Tristate_wrapper.verilog wrapper);
  print_s
    [%message
      ""
        ~pins:(Tristate_wrapper.pins wrapper : (string * Tristate_wrapper.direction) list)
        ~left_off:(Tristate_wrapper.pins_left_off wrapper : string list)]
;;

let%expect_test "with every pin in use, each port is declared whole" =
  show_wrapper (small_wrapper ~read:(fun _ _ -> true) ~output_enable:(fun _ _ -> None) ());
  [%expect
    {|
    // Generated by quartzite. Connects the pins a design uses to top,
    // and joins its input, output, and output-enable ports into bidirectional pins.
    // Do not edit; regenerate instead.
    module top_pads (
        input clock,
        input [3:0] sw,
        inout [3:0] bus,
        inout line,
        output led
    );

      wire [3:0] bus_o;
      wire [3:0] bus_oe;
      wire line_o;
      wire line_oe;

      top core (
          .clock(clock),
          .sw(sw),
          .bus_i(bus),
          .line_i(line),
          .led(led),
          .bus_o(bus_o),
          .bus_oe(bus_oe),
          .line_o(line_o),
          .line_oe(line_oe)
      );

      genvar bus_bit;
      generate
        for (bus_bit = 0; bus_bit < 4; bus_bit = bus_bit + 1) begin : bus_buffer
          assign bus[bus_bit] = bus_oe[bus_bit] ? bus_o[bus_bit] : 1'bz;
        end
      endgenerate
      assign line = line_oe ? line_o : 1'bz;
    endmodule
    ((pins
      ((clock Input) (sw[0] Input) (sw[1] Input) (sw[2] Input) (sw[3] Input)
       (bus[0] Inout) (bus[1] Inout) (bus[2] Inout) (bus[3] Inout) (line Inout)
       (led Output)))
     (left_off ()))
    |}]
;;

let%expect_test "pins the top level does not use are left off" =
  (* Switches 0 and 2 are read. Bus pin 0 drives and is read back, pin 1 only drives,
     pin 2 only reads, and pin 3 does neither. The line pin floats and is not read. *)
  let read port bit =
    match port, bit with
    | "sw", (0 | 2) | "bus_i", (0 | 2) -> true
    | _ -> false
  in
  let output_enable port bit =
    match port, bit with
    | "bus_oe", (0 | 1) -> Some true
    | "bus_oe", _ | "line_oe", _ -> Some false
    | _ -> None
  in
  show_wrapper (small_wrapper ~read ~output_enable ());
  [%expect
    {|
    // Generated by quartzite. Connects the pins a design uses to top,
    // and joins its input, output, and output-enable ports into bidirectional pins.
    // Do not edit; regenerate instead.
    module top_pads (
        input \sw[0] ,
        input \sw[2] ,
        inout \bus[0] ,
        output \bus[1] ,
        input \bus[2] ,
        output led
    );

      wire [3:0] bus_o;
      wire [3:0] bus_oe;
      wire line_o;
      wire line_oe;

      top core (
          .clock(1'b0),
          .sw({1'b0, \sw[2] , 1'b0, \sw[0] }),
          .bus_i({1'b0, \bus[2] , 1'b0, \bus[0] }),
          .line_i(1'b0),
          .led(led),
          .bus_o(bus_o),
          .bus_oe(bus_oe),
          .line_o(line_o),
          .line_oe(line_oe)
      );

      assign \bus[0] = bus_oe[0] ? bus_o[0] : 1'bz;
      assign \bus[1] = bus_o[1];
    endmodule
    ((pins
      ((sw[0] Input) (sw[2] Input) (bus[0] Inout) (bus[1] Output) (bus[2] Input)
       (led Output)))
     (left_off (clock sw[1] sw[3] bus[3] line)))
    |}]
;;

let%expect_test "the wrapper refuses a port the top level does not have" =
  print_exn (fun () ->
    ignore
      (small_wrapper
         ~tristates_width:3
         ~read:(fun _ _ -> true)
         ~output_enable:(fun _ _ -> None)
         ()
       : Tristate_wrapper.t));
  [%expect
    {|
    ("A tristate port names a top-level port that is missing or of another width"
     (pad bus) (direction output) (port bus_oe) (expected_width 4)
     (found_width (3)))
    |}]
;;

(* The DE10-Lite with its header declared wrongly, for the [Board.Make] check. *)
let board_with ~ports ~pins : (module Board_intf.Basic) =
  (module struct
    include De10_lite

    module Peripherals = struct
      include Quartzite_de10_lite.Peripherals

      let tristate_ports = ports
      let pin_groups = [ "gpio", pins ]
    end
  end)
;;

let%expect_test "[Board.check_tristate_ports]" =
  let port = List.hd_exn Gpio.tristate_ports in
  let check what ~tristate_ports ~pins =
    printf "%s: " what;
    print_exn (fun () ->
      Quartzite.Board.check_tristate_ports (board_with ~ports:tristate_ports ~pins) ~pins)
  in
  let pins = Quartzite_de10_lite.Pins.gpio in
  check "the board as it is" ~tristate_ports:[ port ] ~pins;
  check
    "an enable port that does not exist"
    ~tristate_ports:[ { port with output_enable = "gpio_en" } ]
    ~pins;
  check "one pin short" ~tristate_ports:[ port ] ~pins:(List.tl_exn pins);
  [%expect
    {|
    the board as it is: no error
    an enable port that does not exist: ("Board declares a tristate port its peripherals cannot back"
     (board DE10-Lite) (pad gpio)
     ("A tristate port names a top-level port that is missing or of another width"
      (pad gpio) (direction output) (port gpio_en) (expected_width 36)
      (found_width ())))
    one pin short: ("Board declares a tristate port its peripherals cannot back"
     (board DE10-Lite) (pad gpio)
     ("the pad needs one pin per bit" (width 36) (pins_with_that_port 35)))
    |}]
;;

let%expect_test "a header's pins out of index order raise" =
  print_exn (fun () ->
    let module _ = Quartzite_drivers.Gpio.Make (struct
        let pins = List.rev Quartzite_de10_lite.Pins.gpio
      end)
    in
    ());
  [%expect
    {|
    ("A GPIO header's pins must be in index order, bit 0 first" (pad gpio)
     (position 0) (pin gpio[35]))
    |}]
;;
