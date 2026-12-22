open! Core
open Hardcaml
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let mirror (i : Signal.t I.t) = { empty_output with leds = i.switches }

let%expect_test "the register map and layout for the DE10-Lite" =
  List.iter Hil.registers ~f:(fun r ->
    printf
      "0x%02x %-9s %d bits\n"
      (Jtag_master.register_address Hil.registers r.name)
      r.name
      r.width);
  printf "layout 0x%08x, magic 0x%08x\n" Hil.layout Hil.magic;
  [%expect
    {|
    0x00 magic     32 bits
    0x04 layout    32 bits
    0x08 identity  32 bits
    0x0c switches  10 bits
    0x10 keys      2 bits
    0x14 reset     1 bits
    0x18 leds      10 bits
    0x1c display0  8 bits
    0x20 display1  8 bits
    0x24 display2  8 bits
    0x28 display3  8 bits
    0x2c display4  8 bits
    0x30 display5  8 bits
    layout 0x060a020a, magic 0x48494c03
    |}]
;;

let%expect_test "in a HIL build the physical switches do nothing" =
  (* In [Board_sim] the JTAG master is idle so the switch register stays at 0 regardless
     of what the switch inputs are. *)
  let run create =
    let sim = Sim.create create in
    Sim.release_reset sim;
    Sim.set_switches sim 0b1111;
    Sim.cycles sim 4;
    Hardware_shared.Shared.leds_as_int (Sim.leds sim)
  in
  printf
    "production build: 0x%x, HIL build: 0x%x\n"
    (run (fun _ i -> mirror i))
    (run (Hil.harness (fun _ i -> mirror i)));
  [%expect {| production build: 0xf, HIL build: 0x0 |}]
;;

let%expect_test "only a HIL build has the JTAG master" =
  let files ~hil =
    let dir = Stdlib.Filename.temp_dir "test_hil" "" in
    let inputs =
      Project.emit ~hil (fun _ i -> mirror i) ~dir ~project:"hil" ~quartus_version:"18.1"
    in
    List.map (Build_inputs.files_to_write inputs) ~f:fst
  in
  print_s
    [%message
      "" ~production:(files ~hil:false : string list) ~hil:(files ~hil:true : string list)];
  [%expect
    {|
    ((production (de10_lite_top_pads.v))
     (hil (jtag_bridge.qsys de10_lite_top_pads.v)))
    |}]
;;

let%expect_test "the identity follows the files, and the build holds it" =
  let emit create =
    let dir = Stdlib.Filename.temp_dir "test_hil_identity" "" in
    let (_ : Build_inputs.t), identity =
      Project.emit_hil create ~dir ~project:"hil" ~quartus_version:"18.1"
    in
    let verilog = In_channel.read_all (dir ^/ Project.top_name ^ ".v") in
    let constant = Bits.to_bstr (Bits.of_int ~width:32 identity) in
    identity, String.is_substring verilog ~substring:constant
  in
  let first, first_in_verilog = emit (fun _ i -> mirror i) in
  let again, (_ : bool) = emit (fun _ i -> mirror i) in
  let other, (_ : bool) =
    emit (fun _ i -> { empty_output with leds = Signal.( ~: ) i.switches })
  in
  print_s
    [%message
      ""
        ~same_design_same_identity:(first = again : bool)
        ~other_design_other_identity:(first <> other : bool)
        ~verilog_holds_it:(first_in_verilog : bool)];
  [%expect
    {|
    ((same_design_same_identity true) (other_design_other_identity true)
     (verilog_holds_it true))
    |}]
;;

let%expect_test "an observation of the LEDs and displays is one JTAG read" =
  (* A register file the size of the harness's address space and a count of the reads. *)
  let registers = Array.create ~len:16 0 in
  let reads = ref 0 in
  let board =
    Hardware.For_testing.of_functions
      ~read_words:(fun ~address ~words ->
        incr reads;
        Ok (Array.sub registers ~pos:(address / 4) ~len:words))
      ~write_word:(fun ~address value ->
        registers.(address / 4) <- value;
        Ok ())
  in
  let glyph char =
    List.find_exn (List.init 128 ~f:Fn.id) ~f:(fun value ->
      Option.equal
        Char.equal
        (Seven_segment.to_char ~active_low:false (Bits.of_int ~width:8 value))
        (Some char))
  in
  let address name = Jtag_master.register_address Hil.registers name / 4 in
  registers.(address "leds") <- 0b1000000101;
  List.iteri [ '1'; '2'; '3'; '4'; '5'; '6' ] ~f:(fun index char ->
    registers.(address (sprintf "display%d" index)) <- glyph char);
  let observe what =
    let leds = Hardware.leds board in
    let displays = Hardware.displays board in
    printf
      "%-24s leds %s, displays %s, reads so far %d\n"
      what
      (String.of_array (Array.map leds ~f:(fun lit -> if lit then '1' else '0')))
      (String.of_array (Array.map displays ~f:(Option.value ~default:'?')))
      !reads
  in
  observe "first";
  observe "nothing in between";
  registers.(address "leds") <- 0b11;
  observe "the design changed";
  Hardware.elapse board (Time_ns.Span.of_int_ms 1);
  observe "after elapse";
  Hardware.set_switch board 0 true;
  observe "after set_switch";
  [%expect
    {|
    first                    leds 1010000001, displays 123456, reads so far 1
    nothing in between       leds 1010000001, displays 123456, reads so far 1
    the design changed       leds 1010000001, displays 123456, reads so far 1
    after elapse             leds 1100000000, displays 123456, reads so far 2
    after set_switch         leds 1100000000, displays 123456, reads so far 3
    |}]
;;
