open! Core
open Hardcaml
open Quartzite
module Sram = Quartzite_drivers.Sram

let pins ~address_bits =
  let bus port width =
    Pin.bus ~port ~io_standard:Lvttl_3v3 (List.init width ~f:(fun _ -> "PIN_A1"))
  in
  let one port = [ Pin.scalar ~port ~io_standard:Lvttl_3v3 "PIN_A1" ] in
  List.concat
    [ bus "sram_addr" address_bits
    ; bus "sram_dq" 16
    ; one "sram_ce_n"
    ; one "sram_oe_n"
    ; one "sram_we_n"
    ; one "sram_ub_n"
    ; one "sram_lb_n"
    ]
;;

(* A chip of 256 words with the DE2-115's chip's timing. *)
module Tiny = Sram.Make (struct
    let address_bits = 8
    let chip = Sram.Chip.is61wv102416bll_10
    let pins = pins ~address_bits
  end)

let clock_hz = 50_000_000

let harness () =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain =
    Domain.create
      ~clock
      ~clear
      ~spec:{ Clock.name = "clk50"; port = "clock"; frequency_hz = clock_hz }
  in
  let request = Tiny.Request.Of_signal.inputs () in
  let dq = Tiny.I.Of_signal.inputs () in
  let response, pins = Tiny.create domain request ~dq in
  let circuit =
    Circuit.create_exn
      ~name:"sram"
      (Tiny.Response.to_list (Tiny.Response.Of_signal.outputs response)
       @ Tiny.O.to_list (Tiny.O.Of_signal.outputs pins))
  in
  let sim = Cyclesim.create circuit in
  let chip = Tiny.Model.create ~clock_hz () in
  let o = Tiny.O.map Tiny.O.port_names ~f:(Cyclesim.out_port sim) in
  let i = Tiny.I.map Tiny.I.port_names ~f:(Cyclesim.in_port sim) in
  let request = Tiny.Request.map Tiny.Request.port_names ~f:(Cyclesim.in_port sim) in
  let response = Tiny.Response.map Tiny.Response.port_names ~f:(Cyclesim.out_port sim) in
  let cycles = ref 0 in
  let cycle () =
    Tiny.Model.model chip o i;
    Cyclesim.cycle sim;
    incr cycles
  in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  Cyclesim.cycle sim;
  Cyclesim.in_port sim "clear" := Bits.gnd;
  (* [late] reads [readdata] a cycle after [readdatavalid], as a controller whose read
     latency is one too long would. *)
  let access ?(late = false) ?(byteenable = 0b11) ~write ~address ~data () =
    while not (Bits.to_bool !(response.ready)) do
      cycle ()
    done;
    request.valid := Bits.vdd;
    request.write := Bits.of_bool write;
    request.address := Bits.of_int ~width:8 address;
    request.writedata := Bits.of_int ~width:16 data;
    request.byteenable := Bits.of_int ~width:2 byteenable;
    cycle ();
    request.valid := Bits.gnd;
    if write
    then None
    else (
      while not (Bits.to_bool !(response.readdatavalid)) do
        cycle ()
      done;
      if late then cycle ();
      Some (Bits.to_int !(response.readdata)))
  in
  chip, access, cycles
;;

let%expect_test "cycles per access at 50 MHz" =
  printf
    "read: OE low %d cycles; write: WE low %d cycles\n"
    (Tiny.read_cycles ~clock_hz)
    (Tiny.write_cycles ~clock_hz);
  [%expect {| read: OE low 2 cycles; write: WE low 1 cycles |}]
;;

let%expect_test "a walk over the whole memory" =
  let chip, access, cycles = harness () in
  let pattern address = ((address * 0x3B1) + 0x5A5A) land 0xffff in
  for address = 0 to 255 do
    ignore (access ~write:true ~address ~data:(pattern address) () : int option)
  done;
  let errors =
    List.count (List.range 0 256) ~f:(fun address ->
      Option.value_exn (access ~write:false ~address ~data:0 ()) <> pattern address)
  in
  printf
    "errors: %d; %d writes and %d reads in %d cycles\n"
    errors
    (Tiny.Model.writes chip)
    (Tiny.Model.reads chip)
    !cycles;
  [%expect {| errors: 0; 256 writes and 256 reads in 2048 cycles |}]
;;

let%expect_test "byte lanes write one byte of a word" =
  let _, access, _ = harness () in
  ignore (access ~write:true ~address:5 ~data:0x1234 () : int option);
  ignore (access ~write:true ~byteenable:0b10 ~address:5 ~data:0xab00 () : int option);
  ignore (access ~write:true ~byteenable:0b01 ~address:5 ~data:0x00cd () : int option);
  printf "%04x\n" (Option.value_exn (access ~write:false ~address:5 ~data:0 ()));
  [%expect {| abcd |}]
;;

let%expect_test "the model raises when both sides drive the data pins" =
  let chip = Tiny.Model.create ~clock_hz () in
  let o = Tiny.O.map Tiny.O.port_widths ~f:(fun w -> ref (Bits.zero w)) in
  let i = Tiny.I.map Tiny.I.port_widths ~f:(fun w -> ref (Bits.zero w)) in
  (* OE low WE high, both lanes on and the FPGA driving. *)
  o.we_n := Bits.vdd;
  o.dq_oe := Bits.ones 16;
  (match Tiny.Model.model chip o i with
   | () -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("The SRAM model saw the pins do what the chip does not allow"
      (rule "the chip and the FPGA both drive the data pins") (cycle 0)
      (details ()))
    |}]
;;

let%expect_test "a clock too fast for the I/O budgets raises" =
  let domain =
    Domain.create
      ~clock:(Signal.input "clock" 1)
      ~clear:(Signal.input "clear" 1)
      ~spec:{ Clock.name = "clk100"; port = "clock"; frequency_hz = 100_000_000 }
  in
  (match
     Tiny.create
       domain
       (Tiny.Request.Of_signal.inputs ())
       ~dq:(Tiny.I.Of_signal.inputs ())
   with
   | (_ : Signal.t Tiny.Response.t * Signal.t Tiny.O.t) -> print_endline "no error"
   | exception exn -> print_s (Exn.sexp_of_t exn));
  [%expect
    {|
    ("The SRAM controller's clock is too fast for its I/O budgets"
     (clock_hz 100000000) (period_ns 10) (output_max_ns 12) (input_max_ns 12)
     (hint
      "run the controller from a clock with a period of at least the budgets"))
    |}]
;;

let%expect_test "a read captured a cycle late gets a wrong value" =
  let _, access, _ = harness () in
  List.iter [ 1; 2; 3 ] ~f:(fun address ->
    ignore (access ~write:true ~address ~data:(0x1100 * address) () : int option));
  List.iter [ 1; 2; 3 ] ~f:(fun address ->
    let on_time = Option.value_exn (access ~write:false ~address ~data:0 ()) in
    let late = Option.value_exn (access ~late:true ~write:false ~address ~data:0 ()) in
    printf "%d: on time %04x, late %04x\n" address on_time late);
  [%expect
    {|
    1: on time 1100, late eeff
    2: on time 2200, late ddff
    3: on time 3300, late ccff
    |}]
;;

(* Drives the pins by hand one cycle per step and prints what the model raises. *)
let drive_pins ?chip steps =
  let model = Tiny.Model.create ?chip ~clock_hz () in
  let o = Tiny.O.map Tiny.O.port_widths ~f:(fun width -> ref (Bits.zero width)) in
  let i = Tiny.I.map Tiny.I.port_widths ~f:(fun width -> ref (Bits.zero width)) in
  match
    List.iter steps ~f:(fun step ->
      step o;
      Tiny.Model.model model o i)
  with
  | () -> print_endline "no exception"
  | exception exn -> print_endline (Exn.to_string exn)
;;

(* One cycle of the pins: OE and WE each low or high, the FPGA driving [data] or not. Both
   byte lanes on and CE low throughout. *)
let pins ~oe ~we ?data ~address (o : Bits.t ref Tiny.O.t) =
  o.addr := Bits.of_int ~width:8 address;
  o.oe_n := Bits.of_bool (not oe);
  o.we_n := Bits.of_bool (not we);
  o.dq := Bits.of_int ~width:16 (Option.value data ~default:0);
  o.dq_oe := if Option.is_some data then Bits.ones 16 else Bits.zero 16
;;

let%expect_test "the model raises when the FPGA drives as OE rises" =
  drive_pins
    [ pins ~oe:true ~we:false ~address:1
    ; pins ~oe:true ~we:false ~address:1
    ; pins ~oe:false ~we:false ~data:0x1234 ~address:1
    ];
  [%expect
    {|
    ("The SRAM model saw the pins do what the chip does not allow"
      (rule "the FPGA drove the data pins within tHZOE of OE rising") (cycle 2)
      (details ((cycles 0) (needs 1))))
    |}]
;;

let%expect_test "the model raises on an address set up for less than tAW" =
  (* tAW of 30 ns is 2 cycles at 50 MHz. The address changes as WE falls. *)
  drive_pins
    ~chip:{ Sram.Chip.is61wv102416bll_10 with t_aw = 30. }
    [ pins ~oe:false ~we:false ~data:0x1234 ~address:1
    ; pins ~oe:false ~we:true ~data:0x1234 ~address:2
    ; pins ~oe:false ~we:false ~data:0x1234 ~address:2
    ];
  [%expect
    {|
    ("The SRAM model saw the pins do what the chip does not allow"
      (rule "the address was set up for less than tAW before WE rose") (cycle 2)
      (details ((cycles 1) (needs 2))))
    |}]
;;

let%expect_test "the model raises on data set up for less than tSD" =
  (* tSD of 30 ns is 2 cycles at 50 MHz. The data changes as WE falls. *)
  drive_pins
    ~chip:{ Sram.Chip.is61wv102416bll_10 with t_sd = 30. }
    [ pins ~oe:false ~we:false ~data:0x1111 ~address:2
    ; pins ~oe:false ~we:true ~data:0x1234 ~address:2
    ; pins ~oe:false ~we:false ~data:0x1234 ~address:2
    ];
  [%expect
    {|
    ("The SRAM model saw the pins do what the chip does not allow"
      (rule "the data was set up for less than tSD before WE rose") (cycle 2)
      (details ((cycles 1) (needs 2))))
    |}]
;;

let%expect_test "a request of the wrong widths raises" =
  let domain =
    Domain.create
      ~clock:(Signal.input "clock" 1)
      ~clear:(Signal.input "clear" 1)
      ~spec:{ Clock.name = "clk50"; port = "clock"; frequency_hz = clock_hz }
  in
  (* A 16-bit address where the chip has 8 address bits. *)
  let request =
    { (Tiny.Request.Of_signal.inputs ()) with address = Signal.input "wide_address" 16 }
  in
  (match Tiny.create domain request ~dq:(Tiny.I.Of_signal.inputs ()) with
   | (_ : Signal.t Tiny.Response.t * Signal.t Tiny.O.t) -> print_endline "no error"
   | exception exn -> print_s (Exn.sexp_of_t exn));
  [%expect
    {|
    ("An SRAM request has the wrong widths"
     (widths ((valid 1) (write 1) (address 16) (writedata 16) (byteenable 2)))
     (expected ((valid 1) (write 1) (address 8) (writedata 16) (byteenable 2))))
    |}]
;;
