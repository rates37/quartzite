(* board_sim.ml *)
open! Core
open Hardcaml
module Waveform = Hardcaml_waveterm_cyclesim.Waveform

module Make (B : Board_intf.S) = struct
  module Generator = Rtl_generator.Make (B)
  module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O)

  type t =
    { sim : (Bits.t ref Generator.Top.I.t, Bits.t ref Generator.Top.O.t) Cyclesim.t
    ; inputs : Bits.t ref Generator.Top.I.t
    ; outputs : Bits.t ref Generator.Top.O.t
    ; waveform : Waveform.t option
    ; (* What [elapse] converts a span against. The board's primary clock unless a test
         asked for another one. *)
      clock : Clock.t
    ; (* One queue per key, holding the levels a bouncing press still has to apply, one
         per cycle. [press] fills it and [cycles] drains it. *)
      bounce : bool Queue.t array
    }

  (* A mechanical contact makes and breaks several times before it settles. Eight segments
   of equal length is enough chatter to break an undebounced design, and it is a fixed
   pattern rather than a random one so an expect test can reproduce exactly. *)
  let bounce_segments = 8
  let waveform t = t.waveform

  (* Ports are a [Bits.t ref]. Changing one switch means rebuilding the whole word.

     The word goes through an OCaml [int], so this holds only for a port of 62 bits or
     fewer. The widest input port on a board is its switch bank, 18 bits on the DE2-115,
     and a board with more than 62 switches does not exist. [set_switches] takes an [int]
     for the same reason and checks its argument against the width. *)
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

  (* A key reads low when pressed on a board wired that way, so "released" is not
     necessarily zero and the inputs cannot just be left at their initial value. *)
  let key_level ~pressed = if B.keys_active_low then not pressed else pressed

  let create ?(waves = false) ?(clock = B.primary_clock) design =
    let scope = Scope.create ~flatten_design:true () in
    let sim = Sim.create (Generator.create design scope) in
    let waveform, sim =
      if waves
      then (
        let waveform, sim = Waveform.create sim in
        Some waveform, sim)
      else None, sim
    in
    let t =
      { sim
      ; inputs = Cyclesim.inputs sim
      ; outputs = Cyclesim.outputs sim
      ; waveform
      ; clock
      ; bounce = Array.init B.num_keys ~f:(fun _ -> Queue.create ())
      }
    in
    for index = 0 to B.num_keys - 1 do
      set_bit t.inputs.keys ~index ~high:(key_level ~pressed:false)
    done;
    t
  ;;

  let create_simple ?waves ?clock design =
    create ?waves ?clock (fun _scope input -> design input)
  ;;

  let cycles t n =
    for _ = 1 to n do
      Array.iteri t.bounce ~f:(fun index queue ->
        match Queue.dequeue queue with
        | None -> ()
        | Some pressed -> set_bit t.inputs.keys ~index ~high:(key_level ~pressed));
      Cyclesim.cycle t.sim
    done
  ;;

  let release_reset t = cycles t Generator.power_on_reset_cycles

  let elapse t span =
    (* At 50MHz one second is 50 million cycles. Cyclesim is needlessly slow at that scale,
       so for runs that long, compile the design with hardcaml_verilator instead. A design
       written to take its clock as a parameter can be built and simulated at a lower
       frequency, which is what [~clock] is for. *)
    cycles t (Clock.cycles_of_span_exn t.clock span)
  ;;

  let set_switch t index high = set_bit t.inputs.switches ~index ~high

  let set_switches t value =
    (* note: [Bits.of_int] truncates. *)
    if value < 0 || value >= 1 lsl B.num_switches
    then
      raise_s
        [%message
          "Switch value does not fit this board"
            ~(value : int)
            ~switches:(B.num_switches : int)
            ~largest:((1 lsl B.num_switches) - 1 : int)];
    t.inputs.switches := Bits.of_int ~width:B.num_switches value
  ;;

  let set_key ?bounce t index ~pressed =
    if index < 0 || index >= B.num_keys
    then
      raise_s
        [%message
          "No such key on this board" ~(index : int) ~available:(B.num_keys : int)];
    let queue = t.bounce.(index) in
    Queue.clear queue;
    match bounce with
    | None -> set_bit t.inputs.keys ~index ~high:(key_level ~pressed)
    | Some span ->
      let segment = Int.max 1 (Clock.cycles_of_span_exn t.clock span / bounce_segments) in
      for index = 0 to bounce_segments - 1 do
        let level = if index % 2 = 0 then pressed else not pressed in
        for _ = 1 to segment do
          Queue.enqueue queue level
        done
      done;
      (* The chatter ends on the opposite level, so the last entry is the one the contact
         settles at. *)
      Queue.enqueue queue pressed
  ;;

  let press ?bounce t index = set_key ?bounce t index ~pressed:true
  let release ?bounce t index = set_key ?bounce t index ~pressed:false

  module Physical = struct
    let switches t = !(t.inputs.switches)
    let keys t = !(t.inputs.keys)
    let leds t = !(t.outputs.leds)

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

  let leds t = Array.init B.num_leds ~f:(fun index -> get_bit t.outputs.leds ~index)

  let displays t =
    Array.init B.num_seven_segment ~f:(fun index ->
      Seven_segment.to_char
        ~active_low:B.seven_segment_active_low
        (Physical.display t index))
  ;;

  let switch_is_up t index = get_bit t.inputs.switches ~index

  let key_is_pressed t index =
    let high = get_bit t.inputs.keys ~index in
    if B.keys_active_low then not high else high
  ;;

  let to_ascii t =
    (* Padding is worked out from character counts rather than string lengths, because the
       glyphs below are multi-byte and [String.length] would count bytes. *)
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
