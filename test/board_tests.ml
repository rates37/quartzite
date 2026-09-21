(* board_tests.ml *)

(* The conformance suite: everything that has to be true of any board.

   [Make] is applied once per board, and a new board picks up the whole suite in one line.
   Everything covered here exists because boards are quirky - keys that read low, displays
   wired common anode, pins that need an explicit I/O standard - so this is where a board
   port either works or is shown not to.

   Every check prints nothing when the board is fine and complains only when it isn't.
   ppx_expect keys an expectation to its source location, so a suite inside a functor
   shares one expect block across every board it's applied to. Two boards printing
   different output collide with "Test ran multiple times with different test outputs".
   Silence is the only thing several boards can agree on.

   Board-specific output belongs in that board's own test file, where the expect block
   isn't shared. *)

open! Core
open Hardcaml
open Quartzite

(* The checks are functions rather than inline tests so the negative-control tests can
   hand them a deliberately broken board and watch them complain. *)

let check_pin_assignments (module B : Board_intf.S) =
  let module Constraints = Constraints.Make (B) in
  let module Generator = Rtl_generator.Make (B) in
  let qsf = Constraints.qsf ~project:"p" ~top:Generator.top_name () in
  let count substring =
    String.split_lines qsf
    |> List.count ~f:(fun line -> String.is_substring line ~substring)
  in
  let locations = count "set_location_assignment" in
  let standards = count "-name IO_STANDARD" in
  if locations <> standards
  then
    print_s
      [%message
        "A pin was assigned a location but no I/O standard. Unassigned pins default to \
         2.5 V, not to the project setting, and a 2.5 V pin in a 3.3 V bank makes the \
         design unfittable."
          ~board:B.name
          ~(locations : int)
          ~(standards : int)];
  if locations <> List.length B.Pins.all
  then
    print_s
      [%message
        "Not every declared pin reached the .qsf"
          ~board:B.name
          ~emitted:(locations : int)
          ~declared:(List.length B.Pins.all : int)];
  List.iter
    [ "STRATIX_DEVICE_IO_STANDARD"; "RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP" ]
    ~f:(fun assignment ->
      if count assignment <> 1
      then
        print_s
          [%message "Missing or duplicated global" ~board:B.name ~_:(assignment : string)]);
  (* An unconstrained clock gets some default period and then reports timing closure that
     means nothing. *)
  let sdc = Constraints.sdc () in
  List.iter B.clocks ~f:(fun clock ->
    if
      not (String.is_substring sdc ~substring:(Printf.sprintf "get_ports %s]" clock.port))
    then print_s [%message "Clock is not constrained" ~board:B.name ~_:(clock : Clock.t)])
;;

(* Takes the .sdc text and the clocks separately so a negative control can hand it a file
   that leaves a clock out, which no board that [Board.Make] accepts can produce. *)
let check_clock_groups ~what ~clocks ~sdc =
  (* A board with one oscillator has nothing to be unrelated to, and its .sdc says
     nothing about clock groups. *)
  if List.length clocks >= 2
  then (
    let named =
      String.split_lines sdc
      |> List.filter ~f:(fun line -> String.is_prefix line ~prefix:"set_clock_groups ")
      |> List.concat_map ~f:(fun line ->
        (* Everything inside a pair of braces, which is one -group. *)
        String.split_on_chars line ~on:[ '{'; '}' ]
        |> List.filteri ~f:(fun index _ -> index % 2 = 1)
        |> List.concat_map ~f:(String.split ~on:' ')
        |> List.filter ~f:(Fn.non String.is_empty))
    in
    let declared = List.map clocks ~f:(fun (clock : Clock.t) -> clock.name) in
    (* A clock in no group is related to every other clock, so one left out of
       [set_clock_groups] is analysed against oscillators it shares no time base with,
       and the timing report says the design meets timing on a relationship that does not
       exist. *)
    let missing =
      Set.diff (Set.of_list (module String) declared) (Set.of_list (module String) named)
    in
    if not (Set.is_empty missing)
    then
      print_s
        [%message
          "A clock is in no asynchronous clock group, so it is analysed against every \
           other clock on the board"
            ~board:what
            ~clocks:(Set.to_list missing : string list)];
    match List.find_all_dups named ~compare:String.compare with
    | [] -> ()
    | dups ->
      print_s
        [%message
          "A clock is in more than one asynchronous clock group"
            ~board:what
            ~_:(dups : string list)])
;;

let check_ports_match_pins (module B : Board_intf.S) =
  let module Generator = Rtl_generator.Make (B) in
  let module Constraints = Constraints.Make (B) in
  let rtl =
    (Generator.Top.I.(to_list port_names_and_widths)
     @ Generator.Top.O.(to_list port_names_and_widths))
    |> Map.of_alist_exn (module String)
  in
  let assigned =
    Constraints.qsf ~project:"p" ~top:Generator.top_name ()
    |> String.split_lines
    |> List.filter_map ~f:(fun line ->
      match String.split (String.strip line) ~on:' ' with
      | [ "set_location_assignment"; _; "-to"; target ] ->
        Some
          (match String.lsplit2 target ~on:'[' with
           | Some (port, _) -> port
           | None -> target)
      | _ -> None)
    |> List.sort_and_group ~compare:String.compare
    |> List.map ~f:(fun group -> List.hd_exn group, List.length group)
    |> Map.of_alist_exn (module String)
  in
  (* A port with no pin floats, and a pin assigned to a port that doesn't exist is ignored
     by Quartus without a word. Both fail quietly. *)
  Map.iter2 rtl assigned ~f:(fun ~key ~data ->
    match data with
    | `Left width ->
      print_s
        [%message "RTL port has no pin assignment" ~board:B.name ~port:key ~(width : int)]
    | `Right pins ->
      print_s
        [%message
          "Pin assigned to a port the RTL does not have"
            ~board:B.name
            ~port:key
            ~(pins : int)]
    | `Both (width, pins) ->
      if width <> pins
      then
        print_s
          [%message
            "Port width does not match its pin count"
              ~board:B.name
              ~port:key
              ~rtl_width:(width : int)
              ~assigned_pins:(pins : int)])
;;

let check_no_duplicate_pins (module B : Board_intf.S) =
  (* Two ports on one physical pin is always wrong, and easy to do when peripherals are
     added independently. *)
  let duplicates key ~f =
    List.map B.Pins.all ~f
    |> List.find_all_dups ~compare:String.compare
    |> function
    | [] -> ()
    | dups ->
      print_s
        [%message "Assigned more than once" ~board:B.name ~key ~_:(dups : string list)]
  in
  duplicates "location" ~f:(fun pin -> pin.location);
  duplicates "port bit" ~f:Pin.name
;;

let check_message_policy (module B : Board_intf.S) =
  (* A board says what to do about the messages every design on it produces. A code ruled
     on twice puts the reason for it in two places, and only the second rule ever
     applies. *)
  let codes = List.map B.message_policy.rules ~f:(fun rule -> rule.code) in
  (match List.find_all_dups codes ~compare:Int.compare with
   | [] -> ()
   | dups ->
     print_s
       [%message
         "Message code ruled on twice by the board" ~board:B.name ~_:(dups : int list)]);
  List.iter B.message_policy.rules ~f:(fun (rule : Message_policy.rule) ->
    if
      List.exists Message_policy.always_allowed.rules ~f:(fun toolchain ->
        toolchain.code = rule.code)
    then
      print_s
        [%message
          "Message code already ruled on for every board"
            ~board:B.name
            ~code:(rule.code : int)
            ~hint:"drop it from the board; it is in [Message_policy.always_allowed]"];
    if String.is_empty (String.strip rule.because)
    then
      print_s
        [%message "Message rule with no reason" ~board:B.name ~code:(rule.code : int)]);
  (* The severity floor is the design's decision. A board setting it would move it for
     every design on that board, including one that has said nothing about it. *)
  Option.iter B.message_policy.fail_at ~f:(fun fail_at ->
    print_s
      [%message
        "A board sets the severity floor"
          ~board:B.name
          ~(fail_at : Quartus_message.severity)
          ~hint:"[fail_at] belongs to the design's policy, not the board's"])
;;

let check_other_clocks_are_routed (module B : Board_intf.S) =
  (* A design names an oscillator through [other_clocks], and the only thing standing
     between that name and the right physical pin is a lookup by position in [B.clocks].
     Getting it wrong wires a design to the wrong oscillator, which nothing else here
     catches.

     The clock is read as data rather than used to clock a register, because a
     combinational path from the port to an LED is what a simulation can observe. *)
  let module Generator = Rtl_generator.Make (B) in
  let module User = Generator.User_application in
  let module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O) in
  let fields = B.Clocks.(to_list port_names) in
  let clocks = B.Clocks.(to_list clocks) in
  List.iteri (List.zip_exn fields clocks) ~f:(fun index (field, clock) ->
    let create _scope (i : Signal.t User.I.t) =
      { User.empty_output with
        leds =
          B.Leds.map
            B.Leds.port_widths
            ~f:(Signal.uresize (List.nth_exn (B.Clocks.to_list i.other_clocks) index))
      }
    in
    let sim =
      Sim.create (Generator.create create (Scope.create ~flatten_design:true ()))
    in
    let inputs = Cyclesim.inputs sim in
    let outputs = Cyclesim.outputs sim in
    let port =
      List.nth_exn
        inputs.clocks
        (Option.value_exn (List.findi B.clocks ~f:(fun _ c -> Clock.equal c clock)) |> fst)
    in
    List.iter [ 0; 1; 0 ] ~f:(fun level ->
      port := Bits.of_int ~width:1 level;
      Cyclesim.cycle sim;
      let seen =
        Bits.to_int (Bits.select !(List.hd_exn (B.Leds.to_list outputs.leds)) 0 0)
      in
      if seen <> level
      then
        print_s
          [%message
            "A clock named in [Clocks] is not wired to the port it says it is"
              ~board:B.name
              ~(field : string)
              ~(clock : Clock.t)
              ~drove:(level : int)
              ~design_saw:(seen : int)]))
;;

let check_reference_pin_table (module B : Board_intf.S) =
  (* A board for which Intel ships a reference project keeps a trimmed copy of its pin
     assignments at test/reference/<sanitised_name>.qsf, whose header records which
     University Program project it came from. The file's presence is what turns this
     check on, so a board with no reference upstream, or one whose copy nobody has
     extracted yet, is skipped rather than reported. *)
  let vendored = "reference/" ^ B.sanitised_name ^ ".qsf" in
  if Stdlib.Sys.file_exists vendored
  then
    List.iter
      (Qsf.diff (ok_exn (Qsf.load vendored)) B.Pins.all)
      ~f:(function
        | Missing_from_board _ -> ()
        | difference -> print_s [%message B.name ~_:(difference : Qsf.Difference.t)])
;;

module Make (B : Board_intf.S) = struct
  module Board = Design.Make (B)
  open Board

  (* The fixed peripherals' types are abstract inside this functor, as in any design
     written over [Board_intf.S], so a signal goes in and out through [map] and
     [to_list]. The checks drive a design through its keys and observe it on its LEDs, so
     they assume a board has both. Those that need switches skip a board with too few. *)
  let leds signal = B.Leds.map B.Leds.port_widths ~f:(Signal.uresize signal)

  let switches (i : Signal.t User_application.I.t) =
    Signal.concat_lsb (B.Switches.to_list i.switches)
  ;;

  let%expect_test "buttons are presented active high" =
    (* The physical pin reads low when a key is pressed on a board wired that way, and the
       design sees a 1 regardless. That asymmetry is the whole point. *)
    let create _scope (i : Signal.t User_application.I.t) =
      { User_application.empty_output with
        leds = leds (Signal.concat_lsb (B.Keys.to_list i.buttons))
      }
    in
    if B.num_keys > B.num_leds
    then
      print_s [%message "This board has more keys than LEDs; the check needs rewriting"]
    else (
      let sim = Sim.create create in
      Sim.release_reset sim;
      List.init B.num_keys ~f:Fn.id
      |> List.iter ~f:(fun key ->
        Sim.press sim key;
        Sim.cycles sim 1;
        let seen = Bits.to_int (Sim.Physical.leds sim) in
        if seen <> 1 lsl key
        then
          print_s
            [%message
              "Pressing a key did not read as 1 in the design"
                ~board:B.name
                ~(key : int)
                ~design_saw:(seen : int)];
        let pin_high = Bits.to_int (Bits.select (Sim.Physical.keys sim) key key) = 1 in
        if Bool.equal pin_high B.keys_active_low
        then
          print_s
            [%message
              "The key pin is not being driven the way the board says it is wired"
                ~board:B.name
                ~(key : int)
                ~keys_active_low:(B.keys_active_low : bool)
                ~(pin_high : bool)];
        Sim.release sim key;
        Sim.cycles sim 1));
    [%expect {| |}]
  ;;

  let%expect_test "displays are inverted on the pins and read back as characters" =
    if B.num_seven_segment = 0 || B.num_switches < 4
    then ()
    else (
      let create _scope (i : Signal.t User_application.I.t) =
        let glyph = Seven_segment.of_hex_nibble (Signal.select (switches i) 3 0) in
        { User_application.empty_output with
          seven_segment = glyph :: List.tl_exn User_application.empty_output.seven_segment
        }
      in
      let sim = Sim.create create in
      Sim.release_reset sim;
      String.iteri "0123456789AbCdEF" ~f:(fun value expected ->
        Sim.set_switches sim value;
        Sim.cycles sim 1;
        let port = Sim.Physical.display sim 0 in
        (match (Sim.displays sim).(0) with
         | Some character when Char.equal character expected -> ()
         | got ->
           print_s
             [%message
               "Display did not read back as the character the design asked for"
                 ~board:B.name
                 ~(expected : char)
                 ~(got : char option)]);
        (* Reading with the opposite polarity must not give the same answer, or the
           inversion isn't actually being applied. *)
        if
          Option.equal
            Char.equal
            (Seven_segment.to_char ~active_low:(not B.seven_segment_active_low) port)
            (Some expected)
        then
          print_s
            [%message
              "The display reads the same either way round, so the inversion is missing"
                ~board:B.name
                ~(expected : char)]));
    [%expect {| |}]
  ;;

  let%expect_test "the decimal point is the top bit of the display port" =
    if B.num_seven_segment = 0 || B.num_switches < 5 || not B.seven_segment_decimal_point
    then ()
    else (
      let create _scope (i : Signal.t User_application.I.t) =
        let glyph =
          Seven_segment.with_decimal_point
            (Seven_segment.of_hex_nibble (Signal.select (switches i) 3 0))
            (Signal.select (switches i) 4 4)
        in
        { User_application.empty_output with
          seven_segment = glyph :: List.tl_exn User_application.empty_output.seven_segment
        }
      in
      let sim = Sim.create create in
      Sim.release_reset sim;
      let read point =
        Sim.set_switches sim (0x4 lor if point then 1 lsl 4 else 0);
        Sim.cycles sim 1;
        Sim.Physical.display sim 0
      in
      let off = read false
      and on = read true in
      if
        (not (Seven_segment.decimal_point_is_lit on))
        || Seven_segment.decimal_point_is_lit off
      then
        print_s
          [%message
            "The decimal point does not follow what the design drives"
              ~board:B.name
              ~with_point:(Bits.to_bstr on : string)
              ~without:(Bits.to_bstr off : string)];
      (* Only bit 7 should differ; the character must be unaffected. *)
      if not (Bits.equal (Bits.select on 6 0) (Bits.select off 6 0))
      then
        print_s
          [%message
            "The decimal point changed the segments as well"
              ~board:B.name
              ~with_point:(Bits.to_bstr on : string)
              ~without:(Bits.to_bstr off : string)]);
    [%expect {| |}]
  ;;

  let%expect_test "the power-on reset holds, releases once, and stays released" =
    (* Note what this deliberately does not do: assert the reset is exactly
       [power_on_reset_cycles] long and nothing else. That number is read from the same
       place the RTL reads it, so such a check moves with any change to it and catches
       nothing. Shortening the reset is a legitimate design decision; the properties below
       are the ones that would actually be bugs. *)
    let create _scope (i : Signal.t User_application.I.t) =
      { User_application.empty_output with
        leds =
          B.Leds.map B.Leds.port_widths ~f:(fun width ->
            Utilities.free_running_counter
              ~clock:i.clock
              ~clear:i.clear
              ~enable:Signal.vdd
              ~width)
      }
    in
    let running sim = Bits.to_int (Sim.Physical.leds sim) <> 0 in
    let minimum_useful_reset = 8 in
    (* 1. There is a reset at all: the design is held at power-on. *)
    let sim = Sim.create create in
    Sim.cycles sim minimum_useful_reset;
    if running sim
    then
      print_s
        [%message
          "The design started running during reset"
            ~board:B.name
            ~after_cycles:(minimum_useful_reset : int)];
    (* 2. It releases, and [release_reset] is enough for it to have done so. This is also
       what ties [Board_sim]'s idea of the reset length to the generator's. *)
    let sim = Sim.create create in
    Sim.release_reset sim;
    Sim.cycles sim 1;
    if not (running sim)
    then
      print_s
        [%message
          "The design was still held after release_reset, so the reset never lets go"
            ~board:B.name];
    (* 3. It does not come back. A reset that re-asserts periodically would leave a design
       silently restarting. *)
    let sim = Sim.create create in
    let first = ref None in
    let restarted = ref false in
    let previous = ref 0 in
    let wrap = (1 lsl B.num_leds) - 1 in
    for cycle = 1 to 3 * Board.Rtl_generator.power_on_reset_cycles do
      Sim.cycles sim 1;
      let value = Bits.to_int (Sim.Physical.leds sim) in
      if value <> 0 && Option.is_none !first then first := Some cycle;
      if Option.is_some !first && value = 0 && !previous <> wrap then restarted := true;
      previous := value
    done;
    if !restarted
    then print_s [%message "Reset asserted again after releasing" ~board:B.name];
    (* 4. And the release lands where the counter says it should, which is the off-by-one
       check. This one does compare against the constant, but only for the cycle the
       comparison fires on, not for the length being any particular value. *)
    (match !first with
     | Some cycle when cycle = Board.Rtl_generator.power_on_reset_cycles -> ()
     | got ->
       print_s
         [%message
           "The design started at a different cycle than the reset counter implies"
             ~board:B.name
             ~counter_says:(Board.Rtl_generator.power_on_reset_cycles : int)
             ~started_at:(got : int option)]);
    [%expect {| |}]
  ;;

  let%expect_test "a design driving a wrong-width output is rejected, naming the port" =
    let create _scope _i =
      { User_application.empty_output with
        leds = B.Leds.map B.Leds.port_widths ~f:(fun width -> Signal.zero (width + 1))
      }
    in
    (match Sim.create create with
     | _ -> print_s [%message "A wrong width was accepted" ~board:B.name]
     | exception exn ->
       let message = Exn.to_string exn in
       if
         not
           (List.for_all
              B.Leds.(to_list port_names)
              ~f:(fun port -> String.is_substring message ~substring:port))
       then
         print_s
           [%message
             "The error does not name the port that was wrong"
               ~board:B.name
               ~_:(message : string)]);
    [%expect {| |}]
  ;;

  let%expect_test "a design returning the wrong number of displays is told so" =
    if B.num_seven_segment = 0
    then ()
    else (
      let create _scope _i =
        { User_application.empty_output with
          seven_segment = List.tl_exn User_application.empty_output.seven_segment
        }
      in
      match Sim.create create with
      | _ -> print_s [%message "A short display list was accepted" ~board:B.name]
      | exception exn ->
        let message = Exn.to_string exn in
        (* Hardcaml's own error for this is "length mismatch in map2_exn", which tells you
           nothing about displays. *)
        if not (String.is_substring message ~substring:"display")
        then
          print_s
            [%message
              "The error does not explain what went wrong"
                ~board:B.name
                ~_:(message : string)]);
    [%expect {| |}]
  ;;

  let%expect_test "every assigned pin has an explicit I/O standard" =
    check_pin_assignments (module B);
    [%expect {| |}]
  ;;

  let%expect_test "the Verilog ports and the .qsf targets are the same set" =
    check_ports_match_pins (module B);
    [%expect {| |}]
  ;;

  let%expect_test "every oscillator is in exactly one asynchronous clock group" =
    check_clock_groups ~what:B.name ~clocks:B.clocks ~sdc:(Constraints.sdc ());
    [%expect {| |}]
  ;;

  let%expect_test "each named clock reaches a design from the right port" =
    check_other_clocks_are_routed (module B);
    [%expect {| |}]
  ;;

  let%expect_test "no pin is assigned twice" =
    check_no_duplicate_pins (module B);
    [%expect {| |}]
  ;;

  let%expect_test "the board's message rules are its own, and each has a reason" =
    check_message_policy (module B);
    [%expect {| |}]
  ;;

  let%expect_test "the pin table agrees with the vendor reference" =
    check_reference_pin_table (module B);
    [%expect {| |}]
  ;;
end

(* Every board this library supports, run against the suite above.

   Adding a board is one line here. The tests have to be instantiated in the file that
   declares them - ppx_expect ties a test to its source location and refuses to run one
   "from the wrong file" - so this list lives here rather than in each board's own test
   file. Because every check above is silent when it passes, any number of boards can
   share the same expect blocks. *)

module _ = Make (Quartzite_de10_lite.De10_lite)
module _ = Make (Quartzite_de2_115.De2_115)

(* The DE10-Lite with its switches removed. No supported board lacks a fixed peripheral,
   so this stands in for one, and shows that such a board passes the suite. *)
module Without_switches = Board.Make (struct
    include Quartzite_de10_lite.De10_lite
    module Pin_table = Quartzite_de10_lite.Pins

    let name = "DE10-Lite without switches"

    module Switches = Interface.Empty

    let sdc_constraints =
      [ Sdc.false_path_from_pins Pin_table.keys
      ; Sdc.false_path_to_pins (Pin_table.leds @ Pin_table.seven_segment)
      ]
    ;;

    module Pins = struct
      let core =
        List.concat
          [ Pin_table.clocks; Pin_table.keys; Pin_table.leds; Pin_table.seven_segment ]
      ;;
    end
  end)

module _ = Make (Without_switches)
