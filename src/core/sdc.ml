(* sdc.ml *)
open! Base

type t =
  | Create_clock of Clock.t
  | Derive_pll_clocks
  | Derive_clock_uncertainty
  | False_path_from_ports of string list
  | False_path_to_ports of string list
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      }
  | Output_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      }
  | Multicycle of
      { from_ : string
      ; to_ : string
      ; setup : int
      ; hold : int
      }
  | Asynchronous_clock_groups of string list list
  | Raw of string
[@@deriving sexp_of, equal]

let ports_pattern patterns = String.concat ~sep:" " patterns

(* Delays and false paths over no ports would produce [get_ports {}], which Quartus reads
   as a pattern matching nothing and warns about. *)
let to_lines = function
  | Create_clock clock ->
    [ Printf.sprintf
        "create_clock -name %s -period %.3f [get_ports %s]"
        clock.Clock.name
        (Clock.period_ns clock)
        clock.port
    ]
  | Derive_pll_clocks -> [ "derive_pll_clocks" ]
  | Derive_clock_uncertainty -> [ "derive_clock_uncertainty" ]
  | False_path_from_ports [] | False_path_to_ports [] -> []
  | False_path_from_ports patterns ->
    [ Printf.sprintf
        "set_false_path -from [get_ports {%s}] -to [all_registers]"
        (ports_pattern patterns)
    ]
  | False_path_to_ports patterns ->
    [ Printf.sprintf
        "set_false_path -from * -to [get_ports {%s}]"
        (ports_pattern patterns)
    ]
  | Input_delay { ports = []; _ } | Output_delay { ports = []; _ } -> []
  | Input_delay { clock; min_ns; max_ns; ports } ->
    [ Printf.sprintf
        "set_input_delay -clock %s -min %.3f [get_ports {%s}]"
        clock
        min_ns
        (ports_pattern ports)
    ; Printf.sprintf
        "set_input_delay -clock %s -max %.3f [get_ports {%s}]"
        clock
        max_ns
        (ports_pattern ports)
    ]
  | Output_delay { clock; min_ns; max_ns; ports } ->
    [ Printf.sprintf
        "set_output_delay -clock %s -min %.3f [get_ports {%s}]"
        clock
        min_ns
        (ports_pattern ports)
    ; Printf.sprintf
        "set_output_delay -clock %s -max %.3f [get_ports {%s}]"
        clock
        max_ns
        (ports_pattern ports)
    ]
  | Multicycle { from_; to_; setup; hold } ->
    [ Printf.sprintf "set_multicycle_path -from %s -to %s -setup -end %d" from_ to_ setup
    ; Printf.sprintf "set_multicycle_path -from %s -to %s -hold -end %d" from_ to_ hold
    ]
  | Asynchronous_clock_groups [] -> []
  | Asynchronous_clock_groups groups ->
    [ Printf.sprintf
        "set_clock_groups -asynchronous %s"
        (List.map groups ~f:(fun clocks ->
           Printf.sprintf "-group {%s}" (String.concat ~sep:" " clocks))
         |> String.concat ~sep:" ")
    ]
  | Raw line -> [ line ]
;;

let false_path_from_pins pins = False_path_from_ports (Pin.port_patterns pins)
let false_path_to_pins pins = False_path_to_ports (Pin.port_patterns pins)

let asynchronous_clock_groups ~clocks ~related =
  let groups =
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
  in
  match groups with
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
  | Create_clock _ | Derive_pll_clocks | Derive_clock_uncertainty -> 0
  | Asynchronous_clock_groups _ -> 1
  | Input_delay _ | Output_delay _ -> 2
  | False_path_from_ports _ | False_path_to_ports _ | Multicycle _ -> 3
  | Raw _ -> 4
;;

(* Within the clock group the three cases still have an order. Everywhere else the order
   a caller gave is the order that comes out. *)
let rank t =
  let within =
    match t with
    | Create_clock _ -> 0
    | Derive_pll_clocks -> 1
    | Derive_clock_uncertainty -> 2
    | _ -> 0
  in
  group t, within
;;

let sort constraints =
  List.stable_sort constraints ~compare:(Comparable.lift [%compare: int * int] ~f:rank)
;;
