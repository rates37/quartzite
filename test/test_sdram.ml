open! Core
open Hardcaml
open Quartzite
module Sdram = Quartzite_drivers.Sdram

(* A chip of 512 words of 16 bits: 4 row bits, 2 bank bits and 3 column bits, with the
   DE10-Lite's chip's timing. *)
module Tiny_config = struct
  let data_bits = 16
  let row_bits = 4
  let column_bits = 3
  let bank_bits = 2
  let chips = 1
  let cas_latency = 3
  let chip = Sdram.Chip.is42s16320d_7

  let pins =
    let bus port width =
      Pin.bus ~port ~io_standard:Lvttl_3v3 (List.init width ~f:(fun _ -> "PIN_A1"))
    in
    let one port = [ Pin.scalar ~port ~io_standard:Lvttl_3v3 "PIN_A1" ] in
    List.concat
      [ bus "dram_addr" 11
      ; bus "dram_ba" 2
      ; one "dram_cas_n"
      ; one "dram_cke"
      ; one "dram_clk"
      ; one "dram_cs_n"
      ; bus "dram_dq" 16
      ; bus "dram_dqm" 2
      ; one "dram_ras_n"
      ; one "dram_we_n"
      ]
  ;;
end

module Tiny = Sdram.Make (Tiny_config)

let clock_hz = 100_000_000

(* The controller and the model on one clock, driven a request at a time. *)
type harness =
  { sim : Cyclesim.t_port_list
  ; request : Bits.t ref Tiny.Request.t
  ; response : Bits.t ref Tiny.Response.t
  ; chip : Tiny.Model.t
  ; mutable cycles : int
  }

(* [dq_oe_stuck_on] shows the model a controller that never releases the data pins. *)
let harness ?chip ?(dq_oe_stuck_on = false) () =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain =
    Domain.create
      ~clock
      ~clear
      ~spec:{ Clock.name = "sdram"; port = "clock"; frequency_hz = clock_hz }
  in
  let request = Tiny.Request.Of_signal.inputs () in
  let dq = Tiny.I.Of_signal.inputs () in
  let response, pins = Tiny.create (Sdram.Clock.of_domain domain) request ~dq in
  let circuit =
    Circuit.create_exn
      ~name:"sdram"
      (Tiny.Response.to_list (Tiny.Response.Of_signal.outputs response)
       @ Tiny.O.to_list (Tiny.O.Of_signal.outputs pins))
  in
  let sim = Cyclesim.create circuit in
  let chip = Tiny.Model.create ?chip ~clock_hz () in
  let o = Tiny.O.map Tiny.O.port_names ~f:(Cyclesim.out_port sim) in
  let o = if dq_oe_stuck_on then { o with dq_oe = ref (Bits.ones 16) } else o in
  let i = Tiny.I.map Tiny.I.port_names ~f:(Cyclesim.in_port sim) in
  let t =
    { sim
    ; request = Tiny.Request.map Tiny.Request.port_names ~f:(Cyclesim.in_port sim)
    ; response = Tiny.Response.map Tiny.Response.port_names ~f:(Cyclesim.out_port sim)
    ; chip
    ; cycles = 0
    }
  in
  (* The model reads the pins as they stood after the last edge, before the next one. *)
  let cycle () =
    Tiny.Model.model chip o i;
    Cyclesim.cycle sim;
    t.cycles <- t.cycles + 1
  in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  cycle ();
  Cyclesim.in_port sim "clear" := Bits.gnd;
  t, cycle
;;

let bits width value = Bits.of_int ~width value

(* Waits for [ready], then makes one request. Returns the data of a read. [late] reads
   [readdata] a cycle after [readdatavalid], as a controller whose read latency is one too
   long would. *)
let access (t, cycle) ?(late = false) ?(byteenable = 0b11) ~write ~address ~data () =
  while not (Bits.to_bool !(t.response.ready)) do
    cycle ()
  done;
  t.request.valid := Bits.vdd;
  t.request.write := Bits.of_bool write;
  t.request.address := bits Tiny.address_bits address;
  t.request.writedata := bits 16 data;
  t.request.byteenable := bits 2 byteenable;
  cycle ();
  t.request.valid := Bits.gnd;
  if write
  then None
  else (
    while not (Bits.to_bool !(t.response.readdatavalid)) do
      cycle ()
    done;
    if late then cycle ();
    Some (Bits.to_int !(t.response.readdata)))
;;

let pattern ~pass address = ((address * 0x3B1) + (pass * 0x1F1F)) land 0xffff

let walk h ~pass =
  let words = 1 lsl Tiny.address_bits in
  for address = 0 to words - 1 do
    ignore (access h ~write:true ~address ~data:(pattern ~pass address) () : int option)
  done;
  List.init words ~f:(fun address ->
    let read = access h ~write:false ~address ~data:0 () |> Option.value_exn in
    Option.some_if (read <> pattern ~pass address) (address, read))
  |> List.filter_opt
;;

let%expect_test "geometry" =
  printf "%d address bits, %d bytes\n" Tiny.address_bits Tiny.capacity_bytes;
  [%expect {| 9 address bits, 1024 bytes |}]
;;

let%expect_test "a walk over the whole memory, and the commands it took" =
  let ((t, _) as h) = harness () in
  let errors = walk h ~pass:1 in
  printf "errors: %d after %d cycles\n" (List.length errors) t.cycles;
  List.iter (Tiny.Model.commands t.chip) ~f:(fun (name, n) ->
    if not (String.equal name "NOP") then printf "  %-10s %d\n" name n);
  [%expect
    {|
    errors: 0 after 28323 cycles
      ACTIVE     1024
      LOAD_MODE  1
      PRECHARGE  1025
      READ       512
      REFRESH    19
      WRITE      512
    |}]
;;

let%expect_test "byte masks write one byte of a word" =
  let h = harness () in
  ignore (access h ~write:true ~address:5 ~data:0x1234 () : int option);
  ignore (access h ~write:true ~byteenable:0b10 ~address:5 ~data:0xab00 () : int option);
  ignore (access h ~write:true ~byteenable:0b01 ~address:6 ~data:0x00cd () : int option);
  List.iter [ 5; 6 ] ~f:(fun address ->
    printf
      "%d: %04x\n"
      address
      (access h ~write:false ~address ~data:0 () |> Option.value_exn));
  [%expect
    {|
    5: ab34
    6: dacd
    |}]
;;

let%expect_test "data survives many refresh periods" =
  let ((t, cycle) as h) = harness () in
  let errors_before = walk h ~pass:2 in
  (* About 20 refresh periods with no accesses. *)
  for _ = 1 to 16_000 do
    cycle ()
  done;
  let words = 1 lsl Tiny.address_bits in
  let errors_after =
    List.init words ~f:(fun address ->
      let read = access h ~write:false ~address ~data:0 () |> Option.value_exn in
      Option.some_if (read <> pattern ~pass:2 address) address)
    |> List.filter_opt
  in
  printf
    "errors: %d, then %d after waiting; %d refreshes\n"
    (List.length errors_before)
    (List.length errors_after)
    (List.Assoc.find_exn (Tiny.Model.commands t.chip) "REFRESH" ~equal:String.equal);
  [%expect {| errors: 0, then 0 after waiting; 46 refreshes |}]
;;

let%expect_test "the model raises on a command the chip's timing does not allow" =
  (* A chip that needs 30 ns from ACTIVE to READ, where the controller allows 18. *)
  let h = harness ~chip:{ Sdram.Chip.is42s16320d_7 with t_rcd = 30. } () in
  (match access h ~write:false ~address:0 ~data:0 () with
   | _ -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("The SDRAM model saw a command the chip does not allow" (rule tRCD)
      (cycle 20058) (details ((cycles 2) (needs 3))))
    |}]
;;

let%expect_test "a read captured a cycle late gets a wrong value" =
  let h = harness () in
  List.iter [ 1; 2; 3 ] ~f:(fun address ->
    ignore (access h ~write:true ~address ~data:(0x1100 * address) () : int option));
  List.iter [ 1; 2; 3 ] ~f:(fun address ->
    let on_time = access h ~write:false ~address ~data:0 () |> Option.value_exn in
    let late = access h ~late:true ~write:false ~address ~data:0 () |> Option.value_exn in
    printf "%d: on time %04x, late %04x\n" address on_time late);
  [%expect
    {|
    1: on time 1100, late eeff
    2: on time 2200, late ddff
    3: on time 3300, late ccff
    |}]
;;

(* The same chip, but the controller is told the rows need refreshing every 64 s, not every
   64 ms, so it refreshes about once every 7.8 ms. *)
(* Runs a controller built from [Tiny_config] with no requests, against [chip] (the real
   chip by default), and prints how it ended and which commands it sent. *)
module Run_idle (M : sig
    module Request : Interface.S
    module Response : Interface.S
    module I : Interface.S
    module O : Interface.S

    val create
      :  Sdram.Clock.t
      -> Signal.t Request.t
      -> dq:Signal.t I.t
      -> Signal.t Response.t * Signal.t O.t

    module Model : sig
      type t

      val create : ?chip:Sdram.Chip.t -> clock_hz:int -> unit -> t
      val model : t -> Bits.t ref O.t -> Bits.t ref I.t -> unit
      val commands : t -> (string * int) list
    end
  end) =
struct
  let run ?(chip = Sdram.Chip.is42s16320d_7) ~cycles () =
    let clock = Signal.input "clock" 1 in
    let clear = Signal.input "clear" 1 in
    let domain =
      Domain.create
        ~clock
        ~clear
        ~spec:{ Clock.name = "sdram"; port = "clock"; frequency_hz = clock_hz }
    in
    let response, pins =
      M.create
        (Sdram.Clock.of_domain domain)
        (M.Request.Of_signal.inputs ())
        ~dq:(M.I.Of_signal.inputs ())
    in
    let sim =
      Cyclesim.create
        (Circuit.create_exn
           ~name:"sdram"
           (M.Response.to_list (M.Response.Of_signal.outputs response)
            @ M.O.to_list (M.O.Of_signal.outputs pins)))
    in
    let model = M.Model.create ~chip ~clock_hz () in
    let o = M.O.map M.O.port_names ~f:(Cyclesim.out_port sim) in
    let i = M.I.map M.I.port_names ~f:(Cyclesim.in_port sim) in
    (match
       for _ = 1 to cycles do
         M.Model.model model o i;
         Cyclesim.cycle sim
       done
     with
     | () -> print_endline "no exception"
     | exception exn -> print_endline (Exn.to_string exn));
    List.iter (M.Model.commands model) ~f:(fun (name, n) ->
      if List.mem [ "REFRESH"; "LOAD_MODE" ] name ~equal:String.equal
      then printf "  %-10s %d\n" name n)
  ;;
end

(* The same chip, but the controller is told the rows need refreshing every 64 s, not every
   64 ms, so it refreshes about once every 7.8 ms. *)
module Lazy_refresh = Sdram.Make (struct
    include Tiny_config

    let chip = { Sdram.Chip.is42s16320d_7 with refresh_period_ms = 64_000. }
  end)

let%expect_test "the model raises when the refreshes stop, on the cycle the limit passes" =
  (* The model has the real chip's 64 ms. *)
  let module Run = Run_idle (Lazy_refresh) in
  Run.run ~cycles:100_000 ();
  [%expect
    {|
    ("The SDRAM model saw a command the chip does not allow"
      (rule "refresh too late") (cycle 27079)
      (details ((cycles_since_last 7033) (limit 7032))))
      LOAD_MODE  1
      REFRESH    8
    |}]
;;

(* A chip that asks for 300 refreshes at power-up, more than an 8-bit counter holds. *)
let many_refreshes = { Sdram.Chip.is42s16320d_7 with power_up_refreshes = 300 }

module Many_refreshes = Sdram.Make (struct
    include Tiny_config

    let chip = many_refreshes
  end)

let%expect_test "a power-up sequence of more than 255 refreshes" =
  let module Run = Run_idle (Many_refreshes) in
  (* 200 us of power-up wait and 300 refreshes of 6 cycles, then the mode register. *)
  Run.run ~chip:many_refreshes ~cycles:23_000 ();
  [%expect
    {|
    no exception
      LOAD_MODE  1
      REFRESH    301
    |}]
;;

let%expect_test "the model raises when the FPGA drives the data pins as read data arrives"
  =
  let h = harness ~dq_oe_stuck_on:true () in
  (match access h ~write:false ~address:0 ~data:0 () with
   | _ -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("The SDRAM model saw a command the chip does not allow"
      (rule "the chip and the FPGA both drive the data pins") (cycle 20061)
      (details (dq_oe 1111111111111111)))
    |}]
;;

let%expect_test "the model raises on a command the controller does not send" =
  let chip = Tiny.Model.create ~clock_hz () in
  let o = Tiny.O.map Tiny.O.port_widths ~f:(fun width -> ref (Bits.zero width)) in
  let i = Tiny.I.map Tiny.I.port_widths ~f:(fun width -> ref (Bits.zero width)) in
  (* BURST TERMINATE: CS low, RAS and CAS high, WE low. *)
  o.cke := Bits.vdd;
  o.ras_n := Bits.vdd;
  o.cas_n := Bits.vdd;
  (match Tiny.Model.model chip o i with
   | () -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("The SDRAM model saw a command the chip does not allow"
      (rule "a command the controller does not send") (cycle 0)
      (details ((cs_n false) (ras_n true) (cas_n true) (we_n false))))
    |}]
;;

let%expect_test "a request of the wrong widths raises" =
  let domain =
    Domain.create
      ~clock:(Signal.input "clock" 1)
      ~clear:(Signal.input "clear" 1)
      ~spec:{ Clock.name = "sdram"; port = "clock"; frequency_hz = clock_hz }
  in
  (* 32-bit write data where the chip has 16 data bits. *)
  let request =
    { (Tiny.Request.Of_signal.inputs ()) with writedata = Signal.input "wide_data" 32 }
  in
  (match
     Tiny.create (Sdram.Clock.of_domain domain) request ~dq:(Tiny.I.Of_signal.inputs ())
   with
   | (_ : Signal.t Tiny.Response.t * Signal.t Tiny.O.t) -> print_endline "no error"
   | exception exn -> print_s (Exn.sexp_of_t exn));
  [%expect
    {|
    ("An SDRAM request has the wrong widths"
     (widths ((valid 1) (write 1) (address 9) (writedata 32) (byteenable 2)))
     (expected ((valid 1) (write 1) (address 9) (writedata 16) (byteenable 2))))
    |}]
;;
