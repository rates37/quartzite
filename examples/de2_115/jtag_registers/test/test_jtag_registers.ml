(* The slave behind the JTAG master, driven by [Avalon.Sim_master] with byte addresses
   converted to word addresses as [Jtag_master.Hardware] does. The JTAG master itself has
   no simulation model, so the host side is tested by running host.exe against a board. *)

open! Core
open Hardcaml
open Quartzite
open Jtag_registers_de2_115.Jtag_registers
module Master = Avalon.Sim_master (Bus)
module Step = Master.Step

module I = struct
  type 'a t =
    { clock : 'a
    ; clear : 'a
    ; switches : 'a [@bits Board.num_switches]
    ; bus : 'a Bus.Master_to_slave.t [@rtlprefix "m_"]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { bus : 'a Bus.Slave_to_master.t [@rtlprefix "s_"]
    ; leds : 'a [@bits Board.num_leds]
    }
  [@@deriving hardcaml]
end

let circuit (i : _ I.t) =
  let domain = Domain.create ~clock:i.clock ~clear:i.clear ~spec:Board.primary_clock in
  let o = slave ~domain ~switches:i.switches i.bus in
  { O.bus = o.s2m; leds = o.leds }
;;

module Sim = Cyclesim.With_interface (I) (O)

let host_registers = registers ~switches:() ~magic_value:()
let word name = Jtag_master.register_address host_registers name / 4
let ram_word offset = (ram_base / 4) + offset

let%expect_test "registers and block RAM answer at the addresses the host uses" =
  let sim = Sim.create circuit in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs ~clock_edge:Before sim in
  inputs.switches := Bits.of_int ~width:Board.num_switches 0b11000;
  let master =
    Master.create ~master_to_slave:inputs.bus ~slave_to_master:outputs.bus ()
  in
  let reads, leds =
    Step.run_until_finished () ~simulator:sim ~testbench:(fun () ->
      let open Step.Let_syntax in
      let%bind () = Master.write master ~address:(word "leds") 0x2AA in
      let%bind () = Master.write master ~address:(word "scratch") 0xC0DE in
      let%bind () =
        Master.run
          master
          (List.init 4 ~f:(fun k ->
             Master.Write
               { address = ram_word k; data = 0x1111 * (k + 1); byteenable = None }))
        |> Step.map ~f:(fun (_ : int list) -> ())
      in
      let%bind reads =
        Master.run
          master
          (List.map
             [ word "magic"; word "leds"; word "switches"; word "scratch" ]
             ~f:(fun address -> Master.Read { address })
           @ List.init 4 ~f:(fun k -> Master.Read { address = ram_word k }))
      in
      return (reads, Bits.to_int !(outputs.leds)))
  in
  print_s
    [%message
      ""
        ~reads:(List.map reads ~f:(sprintf "0x%x") : string list)
        ~leds:(sprintf "0x%x" leds : string)];
  [%expect
    {|
    ((reads (0x515a0001 0x2aa 0x18 0xc0de 0x1111 0x2222 0x3333 0x4444))
     (leds 0x2aa))
    |}]
;;
