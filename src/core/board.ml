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
            ~device_module_part:(B.Device.part : string)]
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
