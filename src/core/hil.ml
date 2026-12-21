open! Base
open Hardcaml
open Signal

module Make (B : Board_intf.S) = struct
  module Generator = Rtl_generator.Make (B)
  module User_application = Generator.User_application

  module Bus = Avalon.Mm.Make (struct
      let address_bits = 4
      let data_bits = 32
      let burst_bits = 1
    end)

  module Registers = Avalon.Register_file.Make (Bus)
  module Master = Jtag_master.Hardware (Bus)

  let magic = 0x48494C03

  let layout =
    B.num_switches
    lor (B.num_keys lsl 8)
    lor (B.num_leds lsl 16)
    lor (B.num_seven_segment lsl 24)
  ;;

  (* A register is at least one bit wide. A board with no switches still has the
     register, so every board has the same map. *)
  let at_least_one n = Int.max 1 n

  let registers_with ~magic_value ~layout_value ~identity_value ~leds ~displays =
    [ { Avalon.Register_file.name = "magic"; width = 32; access = `Read_only magic_value }
    ; { name = "layout"; width = 32; access = `Read_only layout_value }
    ; { name = "identity"; width = 32; access = `Read_only identity_value }
    ; { name = "switches"
      ; width = at_least_one B.num_switches
      ; access = `Read_write Fn.id
      }
    ; { name = "keys"; width = at_least_one B.num_keys; access = `Read_write Fn.id }
    ; { name = "reset"; width = 1; access = `Read_write Fn.id }
    ; { name = "leds"; width = at_least_one B.num_leds; access = `Read_only leds }
    ]
    @ List.mapi displays ~f:(fun index display ->
      { Avalon.Register_file.name = Printf.sprintf "display%d" index
      ; width = 8
      ; access = `Read_only display
      })
  ;;

  let registers =
    registers_with
      ~magic_value:()
      ~layout_value:()
      ~identity_value:()
      ~leds:()
      ~displays:(List.init B.num_seven_segment ~f:(fun _ -> ()))
  ;;

  let harness
        ?(identity = 0)
        (create : User_application.create_fn)
        scope
        (i : Signal.t User_application.I.t)
    =
    let domain = Domain.create ~clock:i.clock ~clear:i.clear ~spec:B.primary_clock in
    let leds = wire (at_least_one B.num_leds) in
    let displays = List.init B.num_seven_segment ~f:(fun _ -> wire 8) in
    let written, (_ : Signal.t) =
      Master.create
        ~instance:"hil_jtag_master"
        scope
        ~family:B.Device.family
        ~device:B.device
        domain
        ~slave:(fun m2s ->
          Registers.create
            ~clock:i.clock
            ~clear:i.clear
            ~registers:
              (registers_with
                 ~magic_value:(of_int ~width:32 magic)
                 ~layout_value:(of_int ~width:32 layout)
                 ~identity_value:(of_int ~width:32 identity)
                 ~leds
                 ~displays)
            m2s)
    in
    let host_switches, host_keys, host_reset =
      match written with
      | _magic :: _layout :: _identity :: switches :: keys :: reset :: _ ->
        switches, keys, reset
      | _ -> assert false
    in
    let switches =
      if B.num_switches = 0 then i.switches else B.Switches.Of_signal.unpack host_switches
    in
    let buttons =
      if B.num_keys = 0 then i.buttons else B.Keys.Of_signal.unpack host_keys
    in
    (* Only the design's clear. The harness's own registers stay on [i.clear], so a reset
       keeps the switch and key settings and leaves the JTAG connection up. *)
    let o = create scope { i with switches; buttons; clear = i.clear |: host_reset } in
    leds <== if B.num_leds = 0 then gnd else B.Leds.Of_signal.pack o.leds;
    List.iter2_exn displays o.seven_segment ~f:(fun display glyph ->
      display <== concat_msb [ glyph.Seven_segment.dp; glyph.segments ]);
    o
  ;;

  let message_policy = Jtag_master.message_policy
end
