open! Core
open Hardcaml

module Make (B : Board_intf.S) = struct
  module Hil = Hil.Make (B)

  type t =
    { toolchain : Toolchain.t
    ; cable : string
    ; mutable master : Jtag_master.t option
    ; mutable switches : int
    ; mutable keys : int
    }

  let create ?cable toolchain () =
    let open Or_error.Let_syntax in
    let%bind cables = Toolchain.cables toolchain in
    let cables =
      match cable with
      | None -> cables
      | Some name ->
        List.filter cables ~f:(fun (c : Toolchain.Cable.t) -> String.equal c.name name)
    in
    let%map found, (_ : Toolchain.Cable.Device.t) =
      Toolchain.Cable.select cables ~jtag_idcode:B.Device.jtag_idcode
    in
    { toolchain; cable = found.name; master = None; switches = 0; keys = 0 }
  ;;

  let close t =
    Option.iter t.master ~f:Jtag_master.close;
    t.master <- None
  ;;

  let master t =
    match t.master with
    | Some master -> master
    | None ->
      raise_s
        [%message
          "Not connected to a HIL build"
            ~board:(B.name : string)
            ~hint:"call [program] first"]
  ;;

  let ok_exn = Or_error.ok_exn

  let write t name value =
    let width =
      (List.find_exn Hil.registers ~f:(fun r -> String.equal r.name name)).width
    in
    ok_exn
      (Jtag_master.write_register
         (master t)
         Hil.registers
         name
         (Bits.of_int ~width (value land ((1 lsl width) - 1))))
  ;;

  let read t name = ok_exn (Jtag_master.read_register (master t) Hil.registers name)

  (* The cable name jtagconfig gives, e.g., "USB-Blaster [USB-0]". Ends in the bracketed
     port that system-console's service paths contain. *)
  let port_of_cable cable =
    match String.lsplit2 cable ~on:'[' with
    | Some (_, rest) -> String.chop_suffix rest ~suffix:"]" |> Option.value ~default:rest
    | None -> cable
  ;;

  (* Connects to the harness the board runs and checks it is a HIL build for this board
     and for [identity] when given. *)
  let connect_checked t ~identity =
    let open Or_error.Let_syntax in
    let%bind master = Jtag_master.connect ~cable:(port_of_cable t.cable) t.toolchain () in
    let check name ~expected =
      let%bind value = Jtag_master.read_register master Hil.registers name in
      if Bits.to_int value = expected
      then Ok ()
      else
        Or_error.error_s
          [%message
            "The board is not running a HIL build for this board"
              (name : string)
              ~read:(Bits.to_int value : int)
              (expected : int)
              ~hint:"build the design with -hil, or Project.emit ~hil:true"]
    in
    let result =
      let%bind () = check "magic" ~expected:Hil.magic in
      let%bind () = check "layout" ~expected:Hil.layout in
      match identity with
      | None -> Ok ()
      | Some expected -> check "identity" ~expected
    in
    match result with
    | Ok () -> Ok master
    | Error _ as error ->
      Jtag_master.close master;
      error
  ;;

  let program ?identity t ~sof =
    let open Or_error.Let_syntax in
    close t;
    let%map master, outcome =
      match
        Option.map identity ~f:(fun identity ->
          connect_checked t ~identity:(Some identity))
      with
      | Some (Ok master) -> Ok (master, `Already_running)
      | None | Some (Error _) ->
        let%bind () =
          Toolchain.program
            t.toolchain
            ~sof
            ~cable:t.cable
            ~jtag_idcode:B.Device.jtag_idcode
            ()
        in
        let%map master = connect_checked t ~identity in
        master, `Programmed
    in
    t.master <- Some master;
    t.switches <- 0;
    t.keys <- 0;
    write t "switches" 0;
    write t "keys" 0;
    write t "reset" 0;
    outcome
  ;;

  let check_index ~what ~count index =
    if index < 0 || index >= count
    then
      raise_s
        [%message
          "No such control on this board"
            (what : string)
            (index : int)
            ~available:(count : int)
            ~board:(B.name : string)]
  ;;

  let set_bit bits index value =
    if value then bits lor (1 lsl index) else bits land lnot (1 lsl index)
  ;;

  let set_switch t index up =
    check_index ~what:"switch" ~count:B.num_switches index;
    t.switches <- set_bit t.switches index up;
    write t "switches" t.switches
  ;;

  let set_switches t bits =
    if B.num_switches = 0
    then raise_s [%message "This board has no switches" ~board:(B.name : string)];
    t.switches <- bits land ((1 lsl B.num_switches) - 1);
    write t "switches" t.switches
  ;;

  let set_key t index pressed =
    check_index ~what:"key" ~count:B.num_keys index;
    t.keys <- set_bit t.keys index pressed;
    write t "keys" t.keys
  ;;

  let press ?bounce:_ t index = set_key t index true
  let release ?bounce:_ t index = set_key t index false

  let elapse _ span =
    Core_unix.nanosleep (Time_ns.Span.to_sec span) |> (ignore : float -> unit)
  ;;

  (* The two writes take about 3 ms each over JTAG, so the clear is held for over a hundred
     thousand cycles, far longer than the power-on reset. *)
  let reset t =
    write t "reset" 1;
    write t "reset" 0
  ;;

  let leds t =
    if B.num_leds = 0
    then [||]
    else (
      let value = read t "leds" in
      Array.init B.num_leds ~f:(fun index -> Bits.to_bool (Bits.bit value index)))
  ;;

  (* A display register holds the glyph the design drives, active high, with dp in bit
     7. A board without decimal points has 7-bit ports, so the decoding matches. *)
  let displays t =
    Array.init B.num_seven_segment ~f:(fun index ->
      let glyph = read t (sprintf "display%d" index) in
      let glyph =
        if B.seven_segment_decimal_point then glyph else Bits.select glyph 6 0
      in
      Seven_segment.to_char ~active_low:false glyph)
  ;;
end
