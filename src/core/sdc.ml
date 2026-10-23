open! Base

module Collection = struct
  type t =
    | Ports of string list
    | Clocks of string list
    | Registers
    | Keepers of string list
    | Cells of string list
    | Raw of string
  [@@deriving sexp_of, equal]

  let is_empty = function
    | Ports [] | Clocks [] | Keepers [] | Cells [] -> true
    | Ports _ | Clocks _ | Keepers _ | Cells _ | Registers | Raw _ -> false
  ;;

  let braced patterns = Printf.sprintf "{%s}" (String.concat ~sep:" " patterns)

  let to_tcl = function
    | Ports patterns -> Printf.sprintf "[get_ports %s]" (braced patterns)
    | Clocks names -> Printf.sprintf "[get_clocks %s]" (braced names)
    | Registers -> "[all_registers]"
    | Keepers patterns -> Printf.sprintf "[get_keepers %s]" (braced patterns)
    | Cells patterns -> Printf.sprintf "[get_cells %s]" (braced patterns)
    | Raw expression -> expression
  ;;
end

type t =
  | Create_clock of Clock.t
  | Create_virtual_clock of
      { name : string
      ; period_ns : float
      }
  | Create_generated_clock of
      { name : string
      ; source : Collection.t
      ; target : Collection.t
      ; multiply_by : int option
      ; divide_by : int option
      ; phase_degrees : float option
      ; invert : bool
      }
  | Derive_pll_clocks
  | Derive_clock_uncertainty
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  | Output_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  | False_path of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      }
  | Multicycle of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; setup : int
      ; hold : int
      }
  | Max_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Min_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Asynchronous_clock_groups of string list list
  | Exclusive_clock_groups of string list list
  | Raw of string
[@@deriving sexp_of, equal]

let ports_pattern patterns = String.concat ~sep:" " patterns

let path_clauses ~from_ ~to_ ~through =
  let clauses =
    [ "-from", from_; "-through", through; "-to", to_ ]
    |> List.filter_map ~f:(fun (option, collection) ->
      Option.map collection ~f:(fun collection -> option, collection))
  in
  match clauses with
  | [] -> None
  | clauses when List.exists clauses ~f:(fun (_, c) -> Collection.is_empty c) -> None
  | clauses ->
    List.map clauses ~f:(fun (option, collection) ->
      Printf.sprintf "%s %s" option (Collection.to_tcl collection))
    |> String.concat ~sep:" "
    |> Option.return
;;

let clock_groups option groups =
  match groups with
  | [] -> []
  | groups ->
    [ Printf.sprintf
        "set_clock_groups %s %s"
        option
        (List.map groups ~f:(fun clocks ->
           Printf.sprintf "-group {%s}" (String.concat ~sep:" " clocks))
         |> String.concat ~sep:" ")
    ]
;;

let delay_lines command ~clock ~min_ns ~max_ns ~ports ~add_delay =
  match ports with
  (* No ports would give [get_ports {}], which Quartus warns about. *)
  | [] -> []
  | ports ->
    let add_delay = if add_delay then " -add_delay" else "" in
    List.map
      [ "-min", min_ns; "-max", max_ns ]
      ~f:(fun (bound, ns) ->
        Printf.sprintf
          "%s -clock %s%s %s %.3f [get_ports {%s}]"
          command
          clock
          add_delay
          bound
          ns
          (ports_pattern ports))
;;

let to_lines = function
  | Create_clock clock ->
    [ Printf.sprintf
        "create_clock -name %s -period %.3f [get_ports %s]"
        clock.Clock.name
        (Clock.period_ns clock)
        clock.port
    ]
  | Create_virtual_clock { name; period_ns } ->
    [ Printf.sprintf "create_clock -name %s -period %.3f" name period_ns ]
  | Create_generated_clock
      { name; source; target; multiply_by; divide_by; phase_degrees; invert } ->
    let option name value = Option.map value ~f:(Printf.sprintf " -%s %s" name) in
    [ Some (Printf.sprintf "create_generated_clock -name %s" name)
    ; Some (Printf.sprintf " -source %s" (Collection.to_tcl source))
    ; option "multiply_by" (Option.map multiply_by ~f:Int.to_string)
    ; option "divide_by" (Option.map divide_by ~f:Int.to_string)
    ; option "phase" (Option.map phase_degrees ~f:(Printf.sprintf "%.3f"))
    ; (if invert then Some " -invert" else None)
    ; Some (Printf.sprintf " %s" (Collection.to_tcl target))
    ]
    |> List.filter_opt
    |> String.concat
    |> List.return
  | Derive_pll_clocks -> [ "derive_pll_clocks" ]
  | Derive_clock_uncertainty -> [ "derive_clock_uncertainty" ]
  | Input_delay { clock; min_ns; max_ns; ports; add_delay } ->
    delay_lines "set_input_delay" ~clock ~min_ns ~max_ns ~ports ~add_delay
  | Output_delay { clock; min_ns; max_ns; ports; add_delay } ->
    delay_lines "set_output_delay" ~clock ~min_ns ~max_ns ~ports ~add_delay
  | False_path { from_; to_; through } ->
    path_clauses ~from_ ~to_ ~through
    |> Option.map ~f:(Printf.sprintf "set_false_path %s")
    |> Option.to_list
  | Multicycle { from_; to_; through; setup; hold } ->
    (match path_clauses ~from_ ~to_ ~through with
     | None -> []
     | Some clauses ->
       [ Printf.sprintf "set_multicycle_path %s -setup -end %d" clauses setup
       ; Printf.sprintf "set_multicycle_path %s -hold -end %d" clauses hold
       ])
  | Max_delay { from_; to_; through; delay_ns } ->
    path_clauses ~from_ ~to_ ~through
    |> Option.map ~f:(fun clauses ->
      Printf.sprintf "set_max_delay %s %.3f" clauses delay_ns)
    |> Option.to_list
  | Min_delay { from_; to_; through; delay_ns } ->
    path_clauses ~from_ ~to_ ~through
    |> Option.map ~f:(fun clauses ->
      Printf.sprintf "set_min_delay %s %.3f" clauses delay_ns)
    |> Option.to_list
  | Asynchronous_clock_groups groups -> clock_groups "-asynchronous" groups
  | Exclusive_clock_groups groups -> clock_groups "-exclusive" groups
  | Raw line -> [ line ]
;;

let false_path ?from_ ?to_ ?through () = False_path { from_; to_; through }

let multicycle ?from_ ?to_ ?through ~setup ~hold () =
  Multicycle { from_; to_; through; setup; hold }
;;

let max_delay ?from_ ?to_ ?through ~delay_ns () =
  Max_delay { from_; to_; through; delay_ns }
;;

let min_delay ?from_ ?to_ ?through ~delay_ns () =
  Min_delay { from_; to_; through; delay_ns }
;;

let false_path_from_pins pins =
  false_path ~from_:(Ports (Pin.port_patterns pins)) ~to_:Registers ()
;;

(* [-from *] and an omitted [-from] are equivalent in the timing analyser. Vendor .sdc
   files use [-from *]. *)
let false_path_to_pins pins =
  false_path ~from_:(Raw "*") ~to_:(Ports (Pin.port_patterns pins)) ()
;;

let clock_group_names ~clocks ~related =
  List.filter_map clocks ~f:(fun clock ->
    match List.find related ~f:(List.exists ~f:(Clock.equal clock)) with
    | None -> Some [ clock.Clock.name ]
    | Some group ->
      let members =
        List.filter clocks ~f:(fun clock -> List.exists group ~f:(Clock.equal clock))
      in
      if Clock.equal (List.hd_exn members) clock
      then Some (List.map members ~f:(fun clock -> clock.Clock.name))
      else None)
;;

let asynchronous_clock_groups ~clocks ~related =
  match clock_group_names ~clocks ~related with
  | [] | [ _ ] -> Asynchronous_clock_groups []
  | groups -> Asynchronous_clock_groups groups
;;

let group = function
  | Create_clock _
  | Create_virtual_clock _
  | Create_generated_clock _
  | Derive_pll_clocks
  | Derive_clock_uncertainty -> 0
  | Asynchronous_clock_groups _ | Exclusive_clock_groups _ -> 1
  | Input_delay _ | Output_delay _ -> 2
  | False_path _ | Multicycle _ | Max_delay _ | Min_delay _ -> 3
  | Raw _ -> 4
;;

let rank t =
  let within =
    match t with
    | Create_clock _ | Create_virtual_clock _ -> 0
    | Derive_pll_clocks -> 1
    | Create_generated_clock _ -> 2
    | Derive_clock_uncertainty -> 3
    | _ -> 0
  in
  group t, within
;;

let sort constraints =
  List.stable_sort constraints ~compare:(Comparable.lift [%compare: int * int] ~f:rank)
;;

let created_clock = function
  | Create_clock clock -> Some clock.name
  | Create_virtual_clock { name; _ } | Create_generated_clock { name; _ } -> Some name
  | Derive_pll_clocks
  | Derive_clock_uncertainty
  | Input_delay _
  | Output_delay _
  | False_path _
  | Multicycle _
  | Max_delay _
  | Min_delay _
  | Asynchronous_clock_groups _
  | Exclusive_clock_groups _
  | Raw _ -> None
;;

let without_ports t ~ports_gone ~clocks_gone =
  let open Option.Let_syntax in
  (* [None] when a collection named something and every name has gone. *)
  let keep_names names ~gone ~rebuild =
    match List.filter names ~f:(Fn.non gone) with
    | [] when not (List.is_empty names) -> None
    | kept -> Some (rebuild kept)
  in
  let collection (collection : Collection.t) =
    match collection with
    | Ports patterns ->
      keep_names patterns ~gone:ports_gone ~rebuild:(fun kept -> Collection.Ports kept)
    | Clocks names ->
      keep_names names ~gone:clocks_gone ~rebuild:(fun kept -> Collection.Clocks kept)
    | Registers | Keepers _ | Cells _ | Raw _ -> Some collection
  in
  let optional = function
    | None -> Some None
    | Some value -> collection value >>| Option.some
  in
  let groups groups =
    List.filter_map groups ~f:(fun group ->
      match List.filter group ~f:(Fn.non clocks_gone) with
      | [] -> None
      | kept -> Some kept)
  in
  match t with
  | Create_clock clock -> Option.some_if (not (ports_gone clock.port)) t
  | Create_generated_clock clock ->
    let%bind source = collection clock.source in
    let%map target = collection clock.target in
    Create_generated_clock { clock with source; target }
  | Input_delay delay ->
    if clocks_gone delay.clock
    then None
    else
      keep_names delay.ports ~gone:ports_gone ~rebuild:(fun ports ->
        Input_delay { delay with ports })
  | Output_delay delay ->
    if clocks_gone delay.clock
    then None
    else
      keep_names delay.ports ~gone:ports_gone ~rebuild:(fun ports ->
        Output_delay { delay with ports })
  | False_path { from_; to_; through } ->
    let%bind from_ = optional from_ in
    let%bind to_ = optional to_ in
    let%map through = optional through in
    False_path { from_; to_; through }
  | Multicycle path ->
    let%bind from_ = optional path.from_ in
    let%bind to_ = optional path.to_ in
    let%map through = optional path.through in
    Multicycle { path with from_; to_; through }
  | Max_delay path ->
    let%bind from_ = optional path.from_ in
    let%bind to_ = optional path.to_ in
    let%map through = optional path.through in
    Max_delay { path with from_; to_; through }
  | Min_delay path ->
    let%bind from_ = optional path.from_ in
    let%bind to_ = optional path.to_ in
    let%map through = optional path.through in
    Min_delay { path with from_; to_; through }
  | Asynchronous_clock_groups clock_groups ->
    (match groups clock_groups with
     | [] | [ _ ] -> None
     | kept -> Some (Asynchronous_clock_groups kept))
  | Exclusive_clock_groups clock_groups ->
    (match groups clock_groups with
     | [] | [ _ ] -> None
     | kept -> Some (Exclusive_clock_groups kept))
  | Create_virtual_clock _ | Derive_pll_clocks | Derive_clock_uncertainty | Raw _ ->
    Some t
;;

let jtag_pin_false_paths =
  [ false_path ~from_:(Ports [ "altera_reserved_tdi"; "altera_reserved_tms" ]) ()
  ; false_path ~to_:(Ports [ "altera_reserved_tdo" ]) ()
  ]
;;
