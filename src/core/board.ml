(* board.ml *)
open! Base

let sanitise_name name =
  String.map (String.lowercase name) ~f:(fun c -> if Char.is_alphanum c then c else '_')
;;

let check_clocks (module B : Board_intf.Basic) =
  if List.is_empty B.clocks
  then raise_s [%message "Board declares no clocks" ~board:(B.name : string)];
  if not (List.exists B.clocks ~f:(Clock.equal B.primary_clock))
  then
    raise_s
      [%message
        "Board's [primary_clock] is not one of its [clocks]"
          ~board:(B.name : string)
          ~primary_clock:(B.primary_clock : Clock.t)
          ~clocks:(B.clocks : Clock.t list)]
;;

let check_named_clocks (module B : Board_intf.Basic) =
  (* [Clocks] is how a design names an oscillator, and the primary clock is the only one
     reachable without it. *)
  let named_clocks =
    B.Clocks.(to_list (map2 port_names clocks ~f:(fun field clock -> field, clock)))
  in
  List.iter named_clocks ~f:(fun (field, clock) ->
    if Clock.equal clock B.primary_clock
    then
      raise_s
        [%message
          "Board's [Clocks] names the primary clock, which a design already reaches as \
           [clock]"
            ~board:(B.name : string)
            ~(field : string)
            ~(clock : Clock.t)];
    if not (List.exists B.clocks ~f:(Clock.equal clock))
    then
      raise_s
        [%message
          "Board's [Clocks] names a clock that is not one of its [clocks]"
            ~board:(B.name : string)
            ~(field : string)
            ~(clock : Clock.t)
            ~clocks:(B.clocks : Clock.t list)]);
  (match
     List.map named_clocks ~f:(fun (_, clock) -> clock.Clock.port)
     |> List.find_all_dups ~compare:String.compare
   with
   | [] -> ()
   | duplicated ->
     raise_s
       [%message
         "Board's [Clocks] names the same clock twice"
           ~board:(B.name : string)
           ~ports:(duplicated : string list)]);
  List.iter B.clocks ~f:(fun clock ->
    if
      (not (Clock.equal clock B.primary_clock))
      && not (List.exists named_clocks ~f:(fun (_, named) -> Clock.equal named clock))
    then
      raise_s
        [%message
          "Board declares a clock no design can reach"
            ~board:(B.name : string)
            ~(clock : Clock.t)
            ~hint:
              "add a field for it to the board's [Clocks], or drop it from [clocks] \
               along with its pin"])
;;

let check_related_clock_groups (module B : Board_intf.Basic) =
  (* A group naming a clock the board does not have puts a name in [set_clock_groups]
     that no [create_clock] defines, and Quartus reads it as a pattern matching nothing.
     A clock in two groups is a contradiction the .sdc cannot express. *)
  List.iter B.related_clock_groups ~f:(fun group ->
    if List.length group < 2
    then
      raise_s
        [%message
          "Board declares a related clock group of fewer than two clocks, which says \
           nothing"
            ~board:(B.name : string)
            ~(group : Clock.t list)
            ~hint:
              "a clock in no group is already analysed on its own; drop the group, or \
               name the clock it shares a time base with"];
    List.iter group ~f:(fun clock ->
      if not (List.exists B.clocks ~f:(Clock.equal clock))
      then
        raise_s
          [%message
            "Board's [related_clock_groups] names a clock that is not one of its [clocks]"
              ~board:(B.name : string)
              ~(clock : Clock.t)
              ~clocks:(B.clocks : Clock.t list)]));
  match
    List.concat_map
      B.related_clock_groups
      ~f:(List.map ~f:(fun clock -> clock.Clock.name))
    |> List.find_all_dups ~compare:String.compare
  with
  | [] -> ()
  | duplicated ->
    raise_s
      [%message
        "Board's [related_clock_groups] names the same clock twice"
          ~board:(B.name : string)
          ~clocks:(duplicated : string list)]
;;

let check_device (module B : Board_intf.Basic) =
  (* Catches a board paired with a device module for a different part. Left alone it would
     show up much later as something like wrong flash geometry, wrong number of ADC
     blocks, etc. *)
  if not (String.is_prefix B.device ~prefix:B.Device.part)
  then
    raise_s
      [%message
        "Board's [device] is not a part its [Device] describes"
          ~board:(B.name : string)
          ~device:(B.device : string)
          ~device_module_part:(B.Device.part : string)]
;;

let check_counts (module B : Board_intf.Basic) =
  (* [Board_sim] drives and reads a fixed peripheral as one port, and a zero-width port
     fails inside Hardcaml with an error naming nothing the board author wrote. *)
  List.iter
    [ ("Switches", B.Switches.(to_list port_widths))
    ; ("Keys", B.Keys.(to_list port_widths))
    ; ("Leds", B.Leds.(to_list port_widths))
    ]
    ~f:(fun (field, widths) ->
      match widths with
      | [] -> ()
      | [ width ] when width >= 1 -> ()
      | _ ->
        raise_s
          [%message
            "Board declares a fixed peripheral that is not one port of at least one bit"
              ~board:(B.name : string)
              ~(field : string)
              ~(widths : int list)
              ~hint:
                "use [Board_intf.Port] for a peripheral the board has, and \
                 [Interface.Empty] for one it lacks"]);
  if B.num_seven_segment < 0
  then
    raise_s
      [%message
        "Board declares a negative number of seven-segment displays"
          ~board:(B.name : string)
          ~num_seven_segment:(B.num_seven_segment : int)]
;;

let check_port_names (module B : Board_intf.Basic) =
  (* Constraints assigns pins by port name and Quartus ignores an assignment to a port that
     does not exist, so a name that is not in the pin table costs the whole peripheral with
     no diagnostic from the toolchain. *)
  let declared_ports =
    List.map B.Pins.core ~f:(fun (pin : Pin.t) -> pin.port) |> Set.of_list (module String)
  in
  let check_not_empty field port =
    if String.is_empty port
    then
      raise_s
        [%message
          "Board declares an empty RTL port name"
            ~board:(B.name : string)
            ~(field : string)]
  in
  let check_port field port =
    check_not_empty field port;
    if not (Set.mem declared_ports port)
    then
      raise_s
        [%message
          "Board's RTL port name is not a port in its own pin table"
            ~board:(B.name : string)
            ~(field : string)
            ~(port : string)
            ~pin_table_ports:(Set.to_list declared_ports : string list)
            ~hint:"derive the name from the pin table rather than writing it twice"]
  in
  List.iter B.Switches.(to_list port_names) ~f:(check_port "Switches");
  List.iter B.Keys.(to_list port_names) ~f:(check_port "Keys");
  List.iter B.Leds.(to_list port_names) ~f:(check_port "Leds");
  check_not_empty "seven_segment_port" B.seven_segment_port;
  (* Each display is its own port, [seven_segment_port ^ index], so the prefix is checked
     by looking for all of them. *)
  List.init B.num_seven_segment ~f:(fun index ->
    B.seven_segment_port ^ Int.to_string index)
  |> List.iter ~f:(fun port ->
    if not (Set.mem declared_ports port)
    then
      raise_s
        [%message
          "Board has no pins for one of the seven-segment displays it declares"
            ~board:(B.name : string)
            ~num_seven_segment:(B.num_seven_segment : int)
            ~seven_segment_port:(B.seven_segment_port : string)
            ~missing:(port : string)])
;;

let check_io_banks (module B : Board_intf.Basic) ~pins =
  (* The fitter enforces one supply voltage per I/O bank and reports a violation as error
     169026 after several minutes of compiling, naming one of the two pins involved. The
     same check over the same static data runs here and fails much faster. *)
  match B.Device.pin_banks with
  | None -> ()
  | Some pin_banks ->
    (match Io_bank.check ~pin_banks pins with
     | Ok () -> ()
     | Error error ->
       raise_s
         [%message
           "Board's pin table cannot be fitted"
             ~board:(B.name : string)
             ~_:(error : Error.t)])
;;

module Make (B : Board_intf.Basic) = struct
  include B

  let sanitised_name = sanitise_name B.name
  let num_switches = B.Switches.sum_of_port_widths
  let num_keys = B.Keys.sum_of_port_widths
  let num_leds = B.Leds.sum_of_port_widths

  module Pins = struct
    let core = B.Pins.core

    let groups =
      ("core", core) :: B.Peripherals.pin_groups
      |> List.filter ~f:(fun (_, pins) -> not (List.is_empty pins))
    ;;

    let all = List.concat_map groups ~f:snd
  end

  (* Board data is static, so these run as soon as the board is linked. *)
  let () =
    check_clocks (module B);
    check_named_clocks (module B);
    check_related_clock_groups (module B);
    check_device (module B);
    check_counts (module B);
    check_port_names (module B);
    check_io_banks (module B) ~pins:Pins.all
  ;;
end
