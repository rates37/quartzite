open! Core
open Hardcaml
module Waveform = Hardcaml_waveterm_cyclesim.Waveform
module Wave = Hardcaml_waveterm_cyclesim.Wave
module Wave_data = Hardcaml_waveterm_cyclesim.Data

module Make (B : Board_intf.S) = struct
  module Generator = Rtl_generator.Make (B)
  module Memory = Memory.Make (B.Device)
  module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O)

  type t =
    { sim : (Bits.t ref Generator.Top.I.t, Bits.t ref Generator.Top.O.t) Cyclesim.t
    ; inputs : Bits.t ref Generator.Top.I.t
    ; outputs : Bits.t ref Generator.Top.O.t
    ; waveform : Waveform.t option
    ; clock : Clock.t
    ; bounce : bool Queue.t array
      (* Per key, the levels a bouncing press applies on the coming cycles, one per cycle.
         [set_key] fills the queue and [cycles] empties it. *)
    ; reset : Bits.t ref
      (* The input [reset] drives. It is not a port of [Generator.Top], so [driven] does
         not hold it and [stimulus] does not record it. *)
    ; driven : (string * Bits.t ref) list
    ; initial : (string * Bits.t) list
    ; previous : Bits.t array
    ; mutable cycle : int
    ; mutable recorded : Vendor_sim.Stimulus.change list (* Newest first. *)
    ; mutable models :
        (Bits.t ref B.Peripherals.O.t -> Bits.t ref B.Peripherals.I.t -> unit) list
      (* In the order they were attached. *)
    }

  (* A bounce alternates between the two levels in 8 segments of equal length. The pattern
     is deterministic, so an expect test output is reproducible. *)
  let bounce_segments = 8
  let waveform t = t.waveform

  let save_vcd t ~file =
    let waveform =
      match t.waveform with
      | Some waveform -> waveform
      | None ->
        raise_s
          [%message
            "This simulation recorded no waveform, so there is nothing to write"
              ~hint:"pass [~waves:true] to [create]"]
    in
    let traced =
      Array.to_list (Waveform.waves waveform)
      |> List.filter_map ~f:(fun wave ->
        match (wave : Wave.t) with
        | Empty _ | Clock _ -> None
        | Binary (name, data) | Data (name, data, _, _) ->
          Option.some_if
            (not
               (List.exists B.clocks ~f:(fun (clock : Clock.t) ->
                  String.equal clock.port name)))
            (name, data))
    in
    let generator = Vcd.Var.Generator.create () in
    let variable ~name ~width =
      Vcd.Var.create ~name ~id:(Vcd.Var.Generator.next generator) ~width ()
    in
    let clock = variable ~name:t.clock.port ~width:1 in
    let signals =
      List.map traced ~f:(fun (name, data) ->
        variable ~name ~width:(Wave_data.width data), data, ref "")
    in
    let period_ps = Float.iround_nearest_exn (Clock.period_ns t.clock *. 1000.) in
    let recorded =
      List.fold traced ~init:0 ~f:(fun longest (_, data) ->
        Int.max longest (Wave_data.length data))
    in
    Out_channel.with_file file ~f:(fun channel ->
      Vcd.write_header
        channel
        ~config:{ Vcd.Config.default with timescale = Ps 1 }
        ~scopes:
          [ Vcd.Scope.create
              ~name:B.sanitised_name
              ~vars:(clock :: List.map signals ~f:(fun (variable, _, _) -> variable))
              ()
          ];
      for cycle = 0 to recorded - 1 do
        Vcd.write_time channel (cycle * period_ps);
        Vcd.Var.write_string channel clock "1";
        List.iter signals ~f:(fun (variable, data, previous) ->
          if cycle < Wave_data.length data
          then (
            let value = Bits.to_bstr (Wave_data.get data cycle) in
            if not (String.equal value !previous)
            then (
              Vcd.Var.write_string channel variable value;
              previous := value)));
        Vcd.write_time channel ((cycle * period_ps) + (period_ps / 2));
        Vcd.Var.write_string channel clock "0"
      done)
  ;;

  (* The port value passes through an OCaml [int], which limits a port to 62 bits.
     Currently the widest used input on a supported board is the 18 switches of
     the DE2-115. *)
  let set_bit port ~index ~high =
    let width = Bits.width !port in
    if index < 0 || index >= width
    then
      raise_s
        [%message "No such input on this board" ~(index : int) ~available:(width : int)];
    let current = Bits.to_int !port in
    let updated =
      if high then current lor (1 lsl index) else current land lnot (1 lsl index)
    in
    port := Bits.of_int ~width updated
  ;;

  let get_bit port ~index = Bits.to_int (Bits.select !port index index) = 1

  let fixed_port ~peripheral ports =
    match ports with
    | [ port ] -> port
    | _ ->
      raise_s
        [%message
          "This board has no such peripheral"
            ~board:(B.name : string)
            ~(peripheral : string)]
  ;;

  let switches_port inputs =
    fixed_port ~peripheral:"switches" (B.Switches.to_list inputs.Generator.Top.I.switches)
  ;;

  let keys_port inputs =
    fixed_port ~peripheral:"keys" (B.Keys.to_list inputs.Generator.Top.I.keys)
  ;;

  let leds_port outputs =
    fixed_port ~peripheral:"leds" (B.Leds.to_list outputs.Generator.Top.O.leds)
  ;;

  let key_level ~pressed = if B.keys_active_low then not pressed else pressed

  (* Clock ports are excluded. A generated testbench drives them from the board's
     frequencies *)
  let driven_ports inputs =
    let clock_ports = List.map B.clocks ~f:(fun (clock : Clock.t) -> clock.port) in
    Generator.Top.I.(
      to_list (map2 port_names_and_widths inputs ~f:(fun (name, _) port -> name, port)))
    |> List.filter ~f:(fun (name, _) ->
      not (List.mem clock_ports name ~equal:String.equal))
  ;;

  let check_port_widths sim =
    let wrong ports ~find =
      List.filter_map ports ~f:(fun (name, expected) ->
        match Option.try_with (fun () -> find name) with
        | None -> None
        | Some port ->
          let actual = Bits.width !port in
          Option.some_if (actual <> expected) (name, expected, actual))
    in
    let wrong =
      wrong Generator.Top.I.(to_list port_names_and_widths) ~find:(Cyclesim.in_port sim)
      @ wrong
          Generator.Top.O.(to_list port_names_and_widths)
          ~find:(Cyclesim.out_port sim)
    in
    if not (List.is_empty wrong)
    then
      raise_s
        [%message
          "A top-level port has the wrong width"
            ~ports:(wrong : (string * int * int) list)
            ~hint:"each entry is the port, the board's width, and the width driven"]
  ;;

  (* An input of the simulated circuit, ORed into the clear the design receives. The HIL
     harness does the same with a register. *)
  let reset_input = "quartzite_board_sim_reset"

  let create ?(waves = false) ?(clock = B.primary_clock) design =
    let scope = Scope.create ~flatten_design:true () in
    let design scope (i : Signal.t Generator.User_application.I.t) =
      design scope { i with clear = Signal.(i.clear |: input reset_input 1) }
    in
    (* [reset_input] is an input [Generator.Top.I] does not declare, so the port sets
       differ by that one name. [Relaxed] also skips the width check, so
       [check_port_widths] does it. *)
    let sim, build_inputs =
      Build_inputs.collect (fun () ->
        Sim.create
          ~circuit_config:{ Circuit.Config.default with port_checks = Relaxed }
          (Generator.create design scope))
    in
    Or_error.ok_exn (Memory.check_design_fits build_inputs);
    check_port_widths sim;
    let waveform, sim =
      if waves
      then (
        let waveform, sim = Waveform.create sim in
        Some waveform, sim)
      else None, sim
    in
    let inputs = Cyclesim.inputs sim in
    for index = 0 to B.num_keys - 1 do
      set_bit (keys_port inputs) ~index ~high:(key_level ~pressed:false)
    done;
    (* Cyclesim doesn't compute output before its first cycle so the outputs would read 0
       regardless of the logic. Computing them from the registers' power-up values, without a
       clock edge, gives a model's first cycle the levels the board's pins have. *)
    Cyclesim.cycle_after_clock_edge sim;
    let driven = driven_ports inputs in
    { sim
    ; inputs
    ; outputs = Cyclesim.outputs sim
    ; waveform
    ; clock
    ; reset =
        (* A design that never reads its clear leaves no such input, and [reset] has
           nothing to drive. *)
        Option.value
          (Option.try_with (fun () -> Cyclesim.in_port sim reset_input))
          ~default:(ref Bits.gnd)
    ; bounce = Array.init B.num_keys ~f:(fun _ -> Queue.create ())
    ; driven
    ; initial = List.map driven ~f:(fun (name, port) -> name, !port)
    ; previous = Array.of_list_map driven ~f:(fun (_, port) -> !port)
    ; cycle = 0
    ; recorded = []
    ; models = []
    }
  ;;

  let create_simple ?waves ?clock design =
    create ?waves ?clock (fun _scope input -> design input)
  ;;

  (* Runs before each [Cyclesim.cycle], so each change holds the value that edge samples. *)
  let record t =
    List.iteri t.driven ~f:(fun index (port, value) ->
      if not (Bits.equal t.previous.(index) !value)
      then (
        t.previous.(index) <- !value;
        t.recorded
        <- { Vendor_sim.Stimulus.cycle = t.cycle; port; value = !value } :: t.recorded));
    t.cycle <- t.cycle + 1
  ;;

  let cycles t n =
    for _ = 1 to n do
      Array.iteri t.bounce ~f:(fun index queue ->
        match Queue.dequeue queue with
        | None -> ()
        | Some pressed -> set_bit (keys_port t.inputs) ~index ~high:(key_level ~pressed));
      (* Models run before [record], so a value a model drives is part of [stimulus]. *)
      List.iter t.models ~f:(fun model ->
        model t.outputs.peripherals t.inputs.peripherals);
      record t;
      Cyclesim.cycle t.sim
    done
  ;;

  let stimulus t =
    { Vendor_sim.Stimulus.initial = t.initial
    ; changes = List.rev t.recorded
    ; cycles = t.cycle
    }
  ;;

  let attach t model = t.models <- t.models @ [ model ]
  let release_reset t = cycles t Generator.power_on_reset_cycles

  (* Ends the way [release_reset] does: the power-on clear drops one cycle before the
     counter's last, so the design has run one cycle when either returns. *)
  let reset t =
    t.reset := Bits.vdd;
    cycles t (Generator.power_on_reset_cycles - 1);
    t.reset := Bits.gnd;
    cycles t 1
  ;;

  let elapse t span = cycles t (Clock.cycles_of_span_exn t.clock span)
  let set_switch t index high = set_bit (switches_port t.inputs) ~index ~high

  let set_switches t value =
    if value < 0 || value >= 1 lsl B.num_switches
    then
      raise_s
        [%message
          "Switch value does not fit this board"
            ~(value : int)
            ~switches:(B.num_switches : int)
            ~largest:((1 lsl B.num_switches) - 1 : int)];
    switches_port t.inputs := Bits.of_int ~width:B.num_switches value
  ;;

  let set_key ?bounce t index ~pressed =
    let port = keys_port t.inputs in
    if index < 0 || index >= B.num_keys
    then
      raise_s
        [%message
          "No such key on this board" ~(index : int) ~available:(B.num_keys : int)];
    let queue = t.bounce.(index) in
    Queue.clear queue;
    match bounce with
    | None -> set_bit port ~index ~high:(key_level ~pressed)
    | Some span ->
      let segment = Int.max 1 (Clock.cycles_of_span_exn t.clock span / bounce_segments) in
      for index = 0 to bounce_segments - 1 do
        let level = if index % 2 = 0 then pressed else not pressed in
        for _ = 1 to segment do
          Queue.enqueue queue level
        done
      done;
      Queue.enqueue queue pressed
  ;;

  let press ?bounce t index = set_key ?bounce t index ~pressed:true
  let release ?bounce t index = set_key ?bounce t index ~pressed:false

  module Physical = struct
    let switches t = !(switches_port t.inputs)
    let keys t = !(keys_port t.inputs)
    let leds t = !(leds_port t.outputs)

    let display t index =
      match List.nth t.outputs.seven_segment index with
      | Some port -> !port
      | None ->
        raise_s
          [%message
            "No such display on this board"
              ~(index : int)
              ~available:(B.num_seven_segment : int)]
    ;;

    let peripheral_inputs t = t.inputs.peripherals
    let peripheral_outputs t = t.outputs.peripherals
  end

  let leds t =
    Array.init B.num_leds ~f:(fun index -> get_bit (leds_port t.outputs) ~index)
  ;;

  let displays t =
    Array.init B.num_seven_segment ~f:(fun index ->
      Seven_segment.to_char
        ~active_low:B.seven_segment_active_low
        (Physical.display t index))
  ;;

  let switch_is_up t index = get_bit (switches_port t.inputs) ~index

  let key_is_pressed t index =
    let high = get_bit (keys_port t.inputs) ~index in
    if B.keys_active_low then not high else high
  ;;

  let to_string t =
    let reversed n ~f = List.rev (List.init n ~f) in
    let switches =
      String.concat
        (reversed B.num_switches ~f:(fun i -> if switch_is_up t i then "▲" else "▼"))
    in
    let keys =
      String.concat
        ~sep:" "
        (reversed B.num_keys ~f:(fun i -> if key_is_pressed t i then "[*]" else "[ ]"))
    in
    let leds =
      String.concat
        (List.rev
           (Array.to_list (leds t) |> List.map ~f:(fun on -> if on then "●" else "○")))
    in
    let displays =
      String.concat
        (List.rev
           (Array.to_list (displays t)
            |> List.map ~f:(function
              | Some character -> Printf.sprintf "[%c]" character
              | None -> "[?]")))
    in
    (* The glyphs are multi-byte, so widths come from counts. [String.length] returns bytes. *)
    let switches_width = B.num_switches in
    let keys_width = Int.max 0 ((4 * B.num_keys) - 1) in
    let left = Int.max switches_width keys_width in
    let pad text ~width = text ^ String.make (Int.max 0 (left - width)) ' ' in
    String.concat
      [ "SW    "
      ; pad switches ~width:switches_width
      ; "      LEDR  "
      ; leds
      ; "\n"
      ; "KEY   "
      ; pad keys ~width:keys_width
      ; "      HEX   "
      ; displays
      ; "\n"
      ]
  ;;
end
