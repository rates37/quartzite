open! Core
open Hardcaml
open Quartzite

(* The driver against [Jtag_uart.Model], with the host's side exposed. [message] is sent
   by [puts] on [trigger], and each received byte is echoed. *)
module I = struct
  type 'a t =
    { clock : 'a
    ; clear : 'a
    ; trigger : 'a
    ; host_tx_valid : 'a
    ; host_tx_value : 'a [@bits 8]
    ; host_rx_ready : 'a
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { host_rx_valid : 'a
    ; host_rx_value : 'a [@bits 8]
    ; tx_ready : 'a
    ; rx_valid : 'a
    }
  [@@deriving hardcaml]
end

let drop_after_cycles = 40

let circuit ~message (i : _ I.t) =
  let open Signal in
  let domain =
    Domain.create
      ~clock:i.clock
      ~clear:i.clear
      ~spec:{ name = "clk"; port = "clock"; frequency_hz = 1_000 }
  in
  let slave_o = Jtag_uart.Slave.O.Of_signal.wires () in
  let tx = { With_valid.valid = wire 1; value = wire 8 } in
  let o, slave_i = Jtag_uart.driver ~drop_after_cycles domain ~tx ~slave_o in
  let model =
    Jtag_uart.Model.create
      domain
      slave_i
      ~host_tx:{ valid = i.host_tx_valid; value = i.host_tx_value }
      ~host_rx_ready:i.host_rx_ready
  in
  Jtag_uart.Slave.O.Of_signal.assign slave_o model.slave;
  let greeting = Jtag_uart.puts domain ~trigger:i.trigger ~ready:o.tx_ready message in
  tx.valid <== (greeting.valid |: o.rx.valid);
  tx.value <== mux2 greeting.valid greeting.value o.rx.value;
  { O.host_rx_valid = model.host_rx.valid
  ; host_rx_value = model.host_rx.value
  ; tx_ready = o.tx_ready
  ; rx_valid = o.rx.valid
  }
;;

module Sim = Cyclesim.With_interface (I) (O)

type t =
  { sim : (Bits.t ref I.t, Bits.t ref O.t) Cyclesim.t
  ; received : Buffer.t
  ; mutable longest_stall : int
  ; mutable stall : int
  }

let create ~message =
  let sim = Sim.create (circuit ~message) in
  let i = Cyclesim.inputs sim in
  i.clear := Bits.vdd;
  Cyclesim.cycle sim;
  i.clear := Bits.gnd;
  { sim; received = Buffer.create 64; longest_stall = 0; stall = 0 }
;;

(* One cycle. A byte the host side reads is appended to [received]. *)
let cycle t ~host_reads =
  let i = Cyclesim.inputs t.sim in
  let o = Cyclesim.outputs ~clock_edge:Before t.sim in
  i.host_rx_ready := Bits.of_bool host_reads;
  Cyclesim.cycle t.sim;
  if host_reads && Bits.to_bool !(o.host_rx_valid)
  then Buffer.add_char t.received (Char.of_int_exn (Bits.to_int !(o.host_rx_value)));
  if Bits.to_bool !(o.tx_ready)
  then t.stall <- 0
  else (
    t.stall <- t.stall + 1;
    t.longest_stall <- Int.max t.longest_stall t.stall);
  i.trigger := Bits.gnd;
  i.host_tx_valid := Bits.gnd
;;

let run t ~cycles ~host_reads =
  for _ = 1 to cycles do
    cycle t ~host_reads
  done
;;

let type_ t string =
  let i = Cyclesim.inputs t.sim in
  String.iter string ~f:(fun c ->
    i.host_tx_valid := Bits.vdd;
    i.host_tx_value := Bits.of_int ~width:8 (Char.to_int c);
    cycle t ~host_reads:true;
    run t ~cycles:10 ~host_reads:true)
;;

let take t =
  let s = Buffer.contents t.received in
  Buffer.clear t.received;
  s
;;

let%expect_test "typed bytes echo back, and [puts] sends its string" =
  let t = create ~message:"Hello from the FPGA!\r\n" in
  (Cyclesim.inputs t.sim).trigger := Bits.vdd;
  run t ~cycles:300 ~host_reads:true;
  print_s [%sexp (take t : string)];
  type_ t "echo me";
  run t ~cycles:50 ~host_reads:true;
  print_s [%sexp (take t : string)];
  [%expect
    {|
    "Hello from the FPGA!\r\n"
    "echo me"
    |}]
;;

let%expect_test "with no host attached, the FIFO fills, and then bytes are dropped" =
  let message =
    String.init 100 ~f:(fun k -> Char.of_int_exn (Char.to_int 'A' + (k % 26)))
  in
  let t = create ~message in
  (Cyclesim.inputs t.sim).trigger := Bits.vdd;
  run t ~cycles:2000 ~host_reads:false;
  print_s
    [%message "no host" ~longest_stall:(t.longest_stall : int) (drop_after_cycles : int)];
  (* A host attaches and reads what the FIFO holds. *)
  run t ~cycles:200 ~host_reads:true;
  let received = take t in
  print_s
    [%message
      "host attached"
        ~bytes:(String.length received : int)
        ~first:(String.prefix received 5 : string)
        ~last:(String.suffix received 5 : string)];
  (* Sending resumes once there is space. *)
  (Cyclesim.inputs t.sim).trigger := Bits.vdd;
  run t ~cycles:2000 ~host_reads:true;
  print_s [%message "resumed" ~bytes:(String.length (take t) : int)];
  [%expect
    {|
    ("no host" (longest_stall 43) (drop_after_cycles 40))
    ("host attached" (bytes 64) (first ABCDE) (last HIJKL))
    (resumed (bytes 100))
    |}]
;;

let%expect_test "the .qsys takes the board's part and clock" =
  Jtag_uart.qsys ~family:Max_10 ~device:"10M50DAF484C7G" ~clock_hz:50_000_000
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    List.exists
      [ "\"device\""; "deviceFamily"; "clkFreq"; "BufferDepth" ]
      ~f:(fun substring -> String.is_substring line ~substring))
  |> List.iter ~f:(fun line -> print_endline (String.strip line));
  [%expect
    {|
    <parameter name="device" value="10M50DAF484C7G" />
    <parameter name="deviceFamily" value="MAX 10" />
    <parameter name="clkFreq" value="50000000" />
    <parameter name="readBufferDepth" value="64" />
    <parameter name="writeBufferDepth" value="64" />
    |}]
;;

let%expect_test "nios2-terminal arguments" =
  print_s [%sexp (Jtag_uart.Host.arguments () : string list)];
  print_s
    [%sexp
      (Jtag_uart.Host.arguments ~cable:"USB-Blaster [USB-0]" ~quit_after:5 ()
       : string list)];
  [%expect
    {|
    ()
    ("--cable=USB-Blaster [USB-0]" --quit-after=5)
    |}]
;;

let%expect_test "[puts] rejects an empty string" =
  let domain =
    Domain.create
      ~clock:(Signal.input "clock" 1)
      ~clear:Signal.gnd
      ~spec:{ name = "clk"; port = "clock"; frequency_hz = 1_000 }
  in
  (match Jtag_uart.puts domain ~trigger:Signal.vdd ~ready:Signal.vdd "" with
   | (_ : _) -> print_endline "no error raised"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect {| "Jtag_uart.puts needs a non-empty string" |}]
;;
