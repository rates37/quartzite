open! Core
open Hardcaml

module Make (B : Board_intf.S) = struct
  module Hil = Hil.Make (B)

  (* Things done to the harness's register file, so a test can stand in for the JTAG
     master. *)
  type master =
    { read_words : address:int -> words:int -> int array Or_error.t
    ; write_word : address:int -> int -> unit Or_error.t
    ; disconnect : unit -> unit
    }

  type t =
    { connection : (Toolchain.t * string) option
    ; mutable master : master option
    ; mutable switches : int
    ; mutable keys : int
    ; mutable observed : int array option
      (* The LED and display registers as last read until an input changes or time
         passes. *)
    }

  let of_master master =
    { read_words = (fun ~address ~words -> Jtag_master.read_memory master ~address ~words)
    ; write_word = (fun ~address value -> Jtag_master.write32 master ~address value)
    ; disconnect = (fun () -> Jtag_master.close master)
    }
  ;;

  let address name = Jtag_master.register_address Hil.registers name

  let width name =
    (List.find_exn Hil.registers ~f:(fun r -> String.equal r.name name)).width
  ;;

  let observed_registers =
    "leds" :: List.init B.num_seven_segment ~f:(sprintf "display%d")
  ;;

  let () =
    List.iteri observed_registers ~f:(fun index name ->
      if address name <> address "leds" + (4 * index)
      then
        raise_s
          [%message "The LED and display registers are not contiguous" (name : string)])
  ;;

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
    { connection = Some (toolchain, found.name)
    ; master = None
    ; switches = 0
    ; keys = 0
    ; observed = None
    }
  ;;

  let close t =
    Option.iter t.master ~f:(fun master -> master.disconnect ());
    t.master <- None;
    t.observed <- None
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

  (* Every write changes an input so it also drops what was observed. *)
  let write t name value =
    t.observed <- None;
    ok_exn
      ((master t).write_word
         ~address:(address name)
         (value land ((1 lsl width name) - 1)))
  ;;

  (* One read for the LEDs and every display. *)
  let observe t =
    match t.observed with
    | Some words -> words
    | None ->
      let words =
        ok_exn
          ((master t).read_words
             ~address:(address "leds")
             ~words:(List.length observed_registers))
      in
      t.observed <- Some words;
      words
  ;;

  (* The cable name jtagconfig gives, e.g., "USB-Blaster [USB-0]". Ends in the bracketed
     port that system-console's service paths contain. *)
  let port_of_cable cable =
    match String.lsplit2 cable ~on:'[' with
    | Some (_, rest) -> String.chop_suffix rest ~suffix:"]" |> Option.value ~default:rest
    | None -> cable
  ;;

  (* Connects to the harness the board runs and checks it is a HIL build for this board
     and for [identity] when given. *)
  let connect_checked ~toolchain ~cable ~identity =
    let open Or_error.Let_syntax in
    let%bind master = Jtag_master.connect ~cable:(port_of_cable cable) toolchain () in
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
    let%bind toolchain, cable =
      match t.connection with
      | Some connection -> Ok connection
      | None ->
        Or_error.error_s
          [%message "This board has no cable to program through" ~board:(B.name : string)]
    in
    let%map master, outcome =
      match
        Option.map identity ~f:(fun identity ->
          connect_checked ~toolchain ~cable ~identity:(Some identity))
      with
      | Some (Ok master) -> Ok (master, `Already_running)
      | None | Some (Error _) ->
        let%bind () =
          Toolchain.program toolchain ~sof ~cable ~jtag_idcode:B.Device.jtag_idcode ()
        in
        let%map master = connect_checked ~toolchain ~cable ~identity in
        master, `Programmed
    in
    t.master <- Some (of_master master);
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

  let elapse t span =
    t.observed <- None;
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
      let value = (observe t).(0) in
      Array.init B.num_leds ~f:(fun index -> value land (1 lsl index) <> 0))
  ;;

  (* A display register holds the glyph the design drives, active high, with dp in bit
     7. A board without decimal points has 7-bit ports, so the decoding matches. *)
  let displays t =
    Array.init B.num_seven_segment ~f:(fun index ->
      let glyph = Bits.of_int ~width:8 (observe t).(index + 1) in
      let glyph =
        if B.seven_segment_decimal_point then glyph else Bits.select glyph 6 0
      in
      Seven_segment.to_char ~active_low:false glyph)
  ;;

  module For_testing = struct
    let of_functions ~read_words ~write_word =
      { connection = None
      ; master = Some { read_words; write_word; disconnect = Fn.ignore }
      ; switches = 0
      ; keys = 0
      ; observed = None
      }
    ;;
  end
end
