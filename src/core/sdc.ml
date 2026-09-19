(* sdc.ml *)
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

(* [-from], [-through] and [-to] in the order the Quartus documentation writes them, and
   each omitted when the caller gave none. An exception over a collection matching
   nothing, such as [get_ports {}], is what Quartus warns about, so a clause that is
   present and empty suppresses the whole line. *)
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
  (* Delays over no ports would produce [get_ports {}], which Quartus reads as a pattern
     matching nothing and warns about. *)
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

(* [-from *] rather than no [-from] at all: the two mean the same thing to the timing
   analyser, and this is the spelling the vendor .sdc files use. *)
let false_path_to_pins pins =
  false_path ~from_:(Raw "*") ~to_:(Ports (Pin.port_patterns pins)) ()
;;

let clock_group_names ~clocks ~related =
  List.filter_map clocks ~f:(fun clock ->
    match List.find related ~f:(List.exists ~f:(Clock.equal clock)) with
    | None -> Some [ clock.Clock.name ]
    | Some group ->
      (* One entry per group at the position of its first member in [clocks] and in
         [clocks] order within, so the line does not depend on how the board wrote the
         group down. A clock in [related] but not in [clocks] is dropped;
         [Board.check_related_clock_groups] is what rejects one. *)
      let members =
        List.filter clocks ~f:(fun clock -> List.exists group ~f:(Clock.equal clock))
      in
      if Clock.equal (List.hd_exn members) clock
      then Some (List.map members ~f:(fun clock -> clock.Clock.name))
      else None)
;;

let asynchronous_clock_groups ~clocks ~related =
  match clock_group_names ~clocks ~related with
  (* A single group cuts nothing: a clock in no group is related to every other clock,
     so one group of everything is the same as saying nothing at all. *)
  | [] | [ _ ] -> Asynchronous_clock_groups []
  | groups -> Asynchronous_clock_groups groups
;;

(* Clock definitions have to come first, since everything else refers to them by name.
   [derive_clock_uncertainty] belongs with them and after [derive_pll_clocks], because it
   applies to the clocks that exist at the point it runs. Exceptions come last: a false
   path over a path that was never constrained is not an error, but it reads as one. *)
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

(* Within the clock group the cases still have an order: a generated clock names a source
   that has to be defined already, and [derive_pll_clocks] is what defines the PLL output
   a generated clock is most often derived from. Everywhere else the order a caller gave
   is the order that comes out. *)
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
