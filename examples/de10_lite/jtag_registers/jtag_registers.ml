(* A DE10-Lite design the host reads and writes over the JTAG cable.

   Byte addresses, as the host sees them:

   - 0x0000: the register file below. LEDR shows [leds]. HEX3:HEX0 show the low half of
     [scratch].
   - 0x1000 to 0x1FFF: 1024 words of block RAM.

   [host.ml] is the host side. It uses the same [registers] list. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* 2 ^ 11 words, so byte addresses 0x0000 to 0x1FFF. *)
module Bus = Avalon.Mm.Make (struct
    let address_bits = 11
    let data_bits = 32
    let burst_bits = 1
  end)

module Registers = Avalon.Register_file.Make (Bus)

(* Reads as "QZ" followed by a format version, so the host can check it reached this
   design. *)
let magic = 0x515A_0001

(* The register map. The host builds the same list with [()] for every signal, so the
   two cannot disagree about the layout. *)
let registers ~switches ~magic_value =
  [ { Avalon.Register_file.name = "magic"; width = 32; access = `Read_only magic_value }
  ; { name = "leds"; width = num_leds; access = `Read_write Fn.id }
  ; { name = "switches"; width = num_switches; access = `Read_only switches }
  ; { name = "scratch"; width = 32; access = `Read_write Fn.id }
  ]
;;

let ram_base = 0x1000
let ram_words = 1024

type slave_outputs =
  { s2m : Signal.t Bus.Slave_to_master.t
  ; leds : Signal.t
  ; scratch : Signal.t
  }

(* The register file and the RAM, behind one decoder. Word address bit 10 selects the RAM.
   Both answer reads one cycle after acceptance and never stall, so at most one returns
   data on any cycle and their data can be selected by which one is valid. *)
let slave ~(domain : Domain.t) ~switches (m2s : Signal.t Bus.Master_to_slave.t) =
  let select_ram = m2s.address.:(10) in
  let to_registers =
    { m2s with read = m2s.read &: ~:select_ram; write = m2s.write &: ~:select_ram }
  in
  let registers_s2m, written =
    Registers.create
      ~clock:domain.clock
      ~clear:domain.clear
      ~registers:(registers ~switches ~magic_value:(of_int ~width:32 magic))
      to_registers
  in
  let leds, scratch =
    match written with
    | [ _magic; leds; _switches; scratch ] -> leds, scratch
    | _ -> assert false
  in
  (* Whole words only. The RAM ignores [byteenable]. *)
  let ram_readdata =
    Memory.single_port
      ~name:"ram"
      ~clock:domain.clock
      ~address:m2s.address.:[9, 0]
      ~write_enable:(m2s.write &: select_ram)
      ~write_data:m2s.writedata
      ~depth:ram_words
      ()
  in
  let ram_valid = reg (Domain.reg_spec domain) (m2s.read &: select_ram) in
  let s2m =
    { Bus.Slave_to_master.readdata = mux2 ram_valid ram_readdata registers_s2m.readdata
    ; readdatavalid = ram_valid |: registers_s2m.readdatavalid
    ; waitrequest = gnd
    }
  in
  { s2m; leds; scratch }
;;

module Master = Jtag_master.On_board (Bus)

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  (* The host's reset request is not used. *)
  let o, (_ : Signal.t) =
    Master.create scope domain ~slave:(fun m2s ->
      let o = slave ~domain ~switches:i.switches m2s in
      o.s2m, o)
  in
  { empty_output with
    leds = o.leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:4 o.scratch.:[15, 0] ]
  }
;;
