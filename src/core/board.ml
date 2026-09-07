(* board.ml *)
open! Base

module Make (B : Board_intf.Basic) = struct
  include B

  (* Board data is static, so these run as soon as the board is linked. *)
  let () =
    if List.is_empty B.clocks
    then raise_s [%message "Board declares no clocks" ~board:(B.name : string)];
    if not (List.exists B.clocks ~f:(Clock.equal B.primary_clock))
    then
      raise_s
        [%message
          "Board's [primary_clock] is not one of its [clocks]"
            ~board:(B.name : string)
            ~primary_clock:(B.primary_clock : Clock.t)
            ~clocks:(B.clocks : Clock.t list)];
    (* Catches a board paired with a device module for a different part. Left alone it
       would show up much later as something like wrong flash geometry, wrong number of ADC
       blocks, etc. *)
    if not (String.is_prefix B.device ~prefix:B.Device.part)
    then
      raise_s
        [%message
          "Board's [device] is not a part its [Device] describes"
            ~board:(B.name : string)
            ~device:(B.device : string)
            ~device_module_part:(B.Device.part : string)];
    (* [@bits 0] is rejected by the ppx, so a zero here fails inside [User_application] with
       a width error naming nothing the board author wrote. [num_seven_segment] is the one
       count that may be zero, because its ports come from [@length] on a list. *)
    List.iter
      [ "num_switches", B.num_switches
      ; "num_keys", B.num_keys
      ; "num_red_leds", B.num_red_leds
      ]
      ~f:(fun (field, count) ->
        if count < 1
        then
          raise_s
            [%message
              "Board declares a fixed peripheral with no bits, which has no signal to \
               stand for it"
                ~board:(B.name : string)
                ~(field : string)
                ~(count : int)
                ~hint:
                  "switches, keys and the LED bank must have at least one bit; a board \
                   without one expresses that through [Peripherals]"]);
    if B.num_seven_segment < 0
    then
      raise_s
        [%message
          "Board declares a negative number of seven-segment displays"
            ~board:(B.name : string)
            ~num_seven_segment:(B.num_seven_segment : int)];
    (* Constraints assigns pins by port name and Quartus ignores an assignment to a port
       that does not exist, so a name that is not in the pin table costs the whole
       peripheral with no diagnostic from the toolchain. *)
    let declared_ports =
      List.map B.Pins.core ~f:(fun (pin : Pin.t) -> pin.port)
      |> Set.of_list (module String)
    in
    let check_port field port =
      if String.is_empty port
      then
        raise_s
          [%message
            "Board declares an empty RTL port name"
              ~board:(B.name : string)
              ~(field : string)];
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
    check_port "switches_port" B.switches_port;
    check_port "keys_port" B.keys_port;
    check_port "leds_port" B.leds_port;
    if String.is_empty B.seven_segment_port
    then
      raise_s
        [%message
          "Board declares an empty RTL port name"
            ~board:(B.name : string)
            ~field:"seven_segment_port"];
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

  module Pins = struct
    let core = B.Pins.core

    let groups =
      ("core", core) :: B.Peripherals.pin_groups
      |> List.filter ~f:(fun (_, pins) -> not (List.is_empty pins))
    ;;

    let all = List.concat_map groups ~f:snd
  end
end
