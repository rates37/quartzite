open! Base
open Hardcaml
module Type = Signal.Type

let port_name signal =
  match Type.names signal with
  | name :: _ -> name
  | [] ->
    raise_s [%message "A circuit port has no name" ~uid:(Type.uid signal : Type.Uid.t)]
;;

let output_exn circuit name =
  match
    List.find (Circuit.outputs circuit) ~f:(fun port ->
      String.equal (port_name port) name)
  with
  | Some port -> port
  | None ->
    raise_s
      [%message
        "No such output port"
          ~port:(name : string)
          ~outputs:(List.map (Circuit.outputs circuit) ~f:port_name : string list)]
;;

let rec read_bits
          ?database
          ?(ignore_output = fun _ _ -> false)
          ?(on_walk = ignore)
          circuit
  =
  on_walk circuit;
  (* The bits of each signal some output depends on, by uid. A bit is pushed onto [work]
     the first time it is marked, so each bit of each signal is visited once. *)
  let marked = Hashtbl.create (module Int) in
  let key signal = Type.Uid.to_int (Type.uid signal) in
  let work = Stack.create () in
  let mark signal bits =
    match signal with
    | Type.Empty -> ()
    | _ ->
      let current =
        Hashtbl.find_or_add marked (key signal) ~default:(fun () ->
          Array.create ~len:(Type.width signal) false)
      in
      let added =
        Array.map2_exn bits current ~f:(fun wanted have -> wanted && not have)
      in
      if Array.exists added ~f:Fn.id
      then (
        Array.iteri added ~f:(fun bit is_added -> if is_added then current.(bit) <- true);
        Stack.push work (signal, added))
  in
  let all signal = Array.create ~len:(Type.width signal) true in
  (* Instances with a sub-circuit in [database] that some marked bit reaches, by uid. *)
  let pending = Hashtbl.create (module Int) in
  (* Into an instance: its inputs matter as far as the sub-circuit's marked outputs depend
     on them. *)
  let descend (signal, (instantiation : Type.instantiation), sub_circuit) =
    let wanted = Hashtbl.find_exn marked (key signal) in
    let ignore_output name bit =
      match List.Assoc.find instantiation.inst_outputs name ~equal:String.equal with
      | Some (_, low) -> not wanted.(low + bit)
      | None -> false
    in
    let reads = read_bits ?database ~ignore_output ~on_walk sub_circuit in
    List.iter instantiation.inst_inputs ~f:(fun (name, input) ->
      (* The sub-circuit lists only the inputs it reads. *)
      Option.iter (List.Assoc.find reads name ~equal:String.equal) ~f:(mark input))
  in
  let propagate (signal, bits) =
    match (signal : Type.t) with
    | Empty | Const _ -> ()
    | Wire { driver; _ } -> mark !driver bits
    | Select { arg; low; _ } ->
      let into = Array.create ~len:(Type.width arg) false in
      Array.iteri bits ~f:(fun bit wanted -> if wanted then into.(bit + low) <- true);
      mark arg into
    | Cat { args; _ } ->
      (* [args] is most significant first so the last one holds bit 0. *)
      ignore
        (List.fold (List.rev args) ~init:0 ~f:(fun offset arg ->
           let width = Type.width arg in
           mark arg (Array.sub bits ~pos:offset ~len:width);
           offset + width)
         : int)
    | Not { arg; _ } -> mark arg bits
    | Op2 { op = Signal_and | Signal_or | Signal_xor; arg_a; arg_b; _ } ->
      (* Bit n of the result depends on bit n of each operand only. *)
      mark arg_a bits;
      mark arg_b bits
    | Mux { select; cases; _ } ->
      mark select (all select);
      List.iter cases ~f:(fun case -> mark case bits)
    | Inst { instantiation; _ } ->
      (match
         Option.bind database ~f:(fun database ->
           Circuit_database.find database ~mangled_name:instantiation.inst_name)
       with
       | None -> Type.Deps.iter signal ~f:(fun dep -> mark dep (all dep))
       | Some sub_circuit ->
         (* Walked once the work list is empty, so the walk covers every bit wanted from
            the instance by then, however many paths reach it. *)
         Hashtbl.set pending ~key:(key signal) ~data:(signal, instantiation, sub_circuit))
    | _ -> Type.Deps.iter signal ~f:(fun dep -> mark dep (all dep))
  in
  List.iter (Circuit.outputs circuit) ~f:(fun output ->
    let name = port_name output in
    mark
      output
      (Array.init (Type.width output) ~f:(fun bit -> not (ignore_output name bit))));
  (* An instance walked here can mark more bits, and those can reach an instance again
     with bits it was not walked for, so this repeats until nothing new is marked. *)
  let rec search () =
    while not (Stack.is_empty work) do
      propagate (Stack.pop_exn work)
    done;
    if not (Hashtbl.is_empty pending)
    then (
      let instances = Hashtbl.data pending in
      Hashtbl.clear pending;
      List.iter instances ~f:descend;
      search ())
  in
  search ();
  List.map (Circuit.inputs circuit) ~f:(fun input ->
    ( port_name input
    , Option.value_map
        (Hashtbl.find marked (key input))
        ~default:(Array.create ~len:(Type.width input) false)
        ~f:Array.copy ))
;;

let rec constant_bits signal =
  match (signal : Type.t) with
  | Const { constant; _ } ->
    Array.init (Bits.width constant) ~f:(fun bit ->
      Some (Bits.to_int (Bits.select constant bit bit) = 1))
  | Wire { driver; _ } ->
    (match !driver with
     | Empty -> Array.create ~len:(Type.width signal) None
     | driver -> constant_bits driver)
  | Select { arg; high; low; _ } ->
    Array.sub (constant_bits arg) ~pos:low ~len:(high - low + 1)
  | Cat { args; _ } -> Array.concat (List.rev_map args ~f:constant_bits)
  | _ -> Array.create ~len:(Type.width signal) None
;;
