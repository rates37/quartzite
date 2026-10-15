open! Base
open Hardcaml

module type Mm_spec = Avalon_intf.Mm_spec
module type Mm = Avalon_intf.Mm
module type St_spec = Avalon_intf.St_spec
module type St = Avalon_intf.St

let check_width ~interface name width =
  if width < 1
  then
    raise_s
      [%message
        "An Avalon width must be at least 1"
          (interface : string)
          (name : string)
          (width : int)
          ~hint:"Hardcaml has no zero-width signal"]
;;

module Mm = struct
  module Make (Spec : Mm_spec) = struct
    module Spec = Spec

    let () =
      check_width ~interface:"Avalon-MM" "address_bits" Spec.address_bits;
      check_width ~interface:"Avalon-MM" "data_bits" Spec.data_bits;
      check_width ~interface:"Avalon-MM" "burst_bits" Spec.burst_bits;
      if Spec.data_bits % 8 <> 0
      then
        raise_s
          [%message
            "Avalon-MM data_bits must be a multiple of 8"
              ~data_bits:(Spec.data_bits : int)
              ~hint:"byteenable has one bit per byte"]
    ;;

    module Master_to_slave = struct
      type 'a t =
        { address : 'a [@bits Spec.address_bits]
        ; read : 'a
        ; write : 'a
        ; writedata : 'a [@bits Spec.data_bits]
        ; byteenable : 'a [@bits Spec.data_bits / 8]
        ; burstcount : 'a [@bits Spec.burst_bits]
        }
      [@@deriving hardcaml]
    end

    module Slave_to_master = struct
      type 'a t =
        { readdata : 'a [@bits Spec.data_bits]
        ; readdatavalid : 'a
        ; waitrequest : 'a
        }
      [@@deriving hardcaml]
    end
  end
end

module St = struct
  module Make (Spec : St_spec) = struct
    module Spec = Spec

    let () =
      check_width ~interface:"Avalon-ST" "data_bits" Spec.data_bits;
      check_width ~interface:"Avalon-ST" "empty_bits" Spec.empty_bits
    ;;

    module Source = struct
      type 'a t =
        { data : 'a [@bits Spec.data_bits]
        ; valid : 'a
        ; startofpacket : 'a
        ; endofpacket : 'a
        ; empty : 'a [@bits Spec.empty_bits]
        }
      [@@deriving hardcaml]
    end

    module Sink = struct
      type 'a t = { ready : 'a } [@@deriving hardcaml]
    end
  end
end

module Register_file = struct
  type 'a spec =
    { name : string
    ; width : int
    ; access : [ `Read_only of 'a | `Read_write of 'a -> 'a | `Write_only ]
    }

  let address registers name =
    match List.findi registers ~f:(fun _ r -> String.equal r.name name) with
    | Some (i, _) -> i
    | None ->
      raise_s
        [%message
          "No register has this name"
            (name : string)
            ~registers:(List.map registers ~f:(fun r -> r.name) : string list)]
  ;;

  module Make (M : Mm) = struct
    let check ~read_latency ~registers =
      if read_latency < 1
      then
        raise_s
          [%message
            "A register file's read latency must be at least 1" (read_latency : int)];
      (match
         List.find_a_dup registers ~compare:(fun a b -> String.compare a.name b.name)
       with
       | Some r -> raise_s [%message "Two registers share a name" ~name:(r.name : string)]
       | None -> ());
      List.iter registers ~f:(fun r ->
        if r.width < 1 || r.width > M.Spec.data_bits
        then
          raise_s
            [%message
              "A register's width must be between 1 and the bus width"
                ~name:(r.name : string)
                ~width:(r.width : int)
                ~data_bits:(M.Spec.data_bits : int)];
        match r.access with
        | `Read_only s when Signal.width s <> r.width ->
          raise_s
            [%message
              "A read-only register's signal does not match its declared width"
                ~name:(r.name : string)
                ~width:(r.width : int)
                ~signal_width:(Signal.width s : int)]
        | _ -> ());
      let capacity = 1 lsl Int.min M.Spec.address_bits 30 in
      if List.length registers > capacity
      then
        raise_s
          [%message
            "More registers than the address width can reach"
              ~registers:(List.length registers : int)
              ~address_bits:(M.Spec.address_bits : int)]
    ;;

    let create
          ?(read_latency = 1)
          ?(stall = Signal.gnd)
          ~clock
          ~clear
          ~registers
          (m2s : Signal.t M.Master_to_slave.t)
      =
      let open Signal in
      check ~read_latency ~registers;
      let spec = Reg_spec.create ~clock ~clear () in
      let data_bits = M.Spec.data_bits in
      let accept = ~:stall in
      let do_write = m2s.write &: accept in
      let do_read = m2s.read &: accept in
      let byte_mask =
        List.init (data_bits / 8) ~f:(fun b -> repeat m2s.byteenable.:(b) 8) |> concat_lsb
      in
      let stored =
        List.mapi registers ~f:(fun i r ->
          match r.access with
          | `Read_only _ -> None
          | `Read_write _ | `Write_only ->
            let selected = do_write &: (m2s.address ==:. i) in
            let data = m2s.writedata.:[r.width - 1, 0] in
            let mask = byte_mask.:[r.width - 1, 0] in
            Some
              (reg_fb spec ~width:r.width ~f:(fun q ->
                 mux2 selected (data &: mask |: (q &: ~:mask)) q)))
      in
      let readback =
        List.map2_exn registers stored ~f:(fun r q ->
          match r.access, q with
          | `Read_only s, _ -> uresize s data_bits
          | `Read_write _, Some q -> uresize q data_bits
          | `Write_only, _ | `Read_write _, None -> zero data_bits)
      in
      (* [mux] repeats its last input for every address past the end, so a trailing zero
         makes reads of unmapped addresses return 0. *)
      let readback =
        if List.length readback < 1 lsl Int.min M.Spec.address_bits 30
        then readback @ [ zero data_bits ]
        else readback
      in
      let readdata_now =
        match readback with
        | [ only ] -> only
        | _ -> mux m2s.address readback
      in
      let s2m =
        { M.Slave_to_master.readdata = pipeline spec ~n:read_latency readdata_now
        ; readdatavalid = pipeline spec ~n:read_latency do_read
        ; waitrequest = stall
        }
      in
      let written =
        List.map2_exn registers stored ~f:(fun r q ->
          match r.access, q with
          | `Read_only s, _ -> s
          | `Read_write f, Some q -> f q
          | `Write_only, Some q -> q
          | (`Read_write _ | `Write_only), None ->
            raise_s [%message "unreachable: a writable register has no storage"])
      in
      s2m, written
    ;;
  end
end

module Sim_master (M : Mm) = struct
  module Step = Hardcaml_step_testbench.Imperative.Cyclesim

  type command =
    | Read of { address : int }
    | Write of
        { address : int
        ; data : int
        ; byteenable : int option
        }
  [@@deriving sexp_of]

  type t =
    { master_to_slave : Bits.t ref M.Master_to_slave.t
    ; slave_to_master : Bits.t ref M.Slave_to_master.t
    ; timeout_cycles : int
    ; mutable stalled_cycles : int
    }

  let create ?(timeout_cycles = 1000) ~master_to_slave ~slave_to_master () =
    if M.Spec.data_bits > 62
    then
      raise_s
        [%message
          "The simulation master holds data in an OCaml int, which is 62 bits wide"
            ~data_bits:(M.Spec.data_bits : int)];
    { master_to_slave; slave_to_master; timeout_cycles; stalled_cycles = 0 }
  ;;

  let stalled_cycles t = t.stalled_cycles
  let all_bytes = (1 lsl (M.Spec.data_bits / 8)) - 1

  let drive t command =
    let m = t.master_to_slave in
    let set port value = port := Bits.of_int ~width:(Bits.width !port) value in
    set m.burstcount 1;
    match command with
    | None ->
      set m.read 0;
      set m.write 0
    | Some (Read { address }) ->
      set m.address address;
      set m.read 1;
      set m.write 0
    | Some (Write { address; data; byteenable }) ->
      set m.address address;
      set m.writedata data;
      set m.byteenable (Option.value byteenable ~default:all_bytes);
      set m.read 0;
      set m.write 1
  ;;

  let run t commands =
    let open Step.Let_syntax in
    let s = t.slave_to_master in
    let expected =
      List.count commands ~f:(function
        | Read _ -> true
        | Write _ -> false)
    in
    let results = Queue.create () in
    let rec loop commands ~waited =
      if List.is_empty commands && Queue.length results = expected
      then (
        drive t None;
        return (Queue.to_list results))
      else if waited > t.timeout_cycles
      then
        raise_s
          [%message
            "The Avalon slave did not respond"
              ~cycles:(waited : int)
              ~pending_commands:(commands : command list)
              ~reads_returned:(Queue.length results : int)
              ~reads_expected:(expected : int)]
      else (
        drive t (List.hd commands);
        let%bind () = Step.cycle () in
        let returned = Bits.to_bool !(s.readdatavalid) in
        if returned then Queue.enqueue results (Bits.to_int !(s.readdata));
        match commands with
        | _ :: rest when not (Bits.to_bool !(s.waitrequest)) -> loop rest ~waited:0
        | [] -> loop [] ~waited:(if returned then 0 else waited + 1)
        | _ :: _ ->
          t.stalled_cycles <- t.stalled_cycles + 1;
          loop commands ~waited:(waited + 1))
    in
    loop commands ~waited:0
  ;;

  let read t ~address =
    let open Step.Let_syntax in
    match%map run t [ Read { address } ] with
    | [ data ] -> data
    | results -> raise_s [%message "Expected one read result" (results : int list)]
  ;;

  let write ?byteenable t ~address data =
    let open Step.Let_syntax in
    let%map (_ : int list) = run t [ Write { address; data; byteenable } ] in
    ()
  ;;
end
