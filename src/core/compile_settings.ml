(* compile_settings.ml *)
open! Base

(* Quartus writes a value containing a space in quotes and leaves a single word bare, and
   an unquoted multi-word value is a syntax error in the .qsf. *)
let value_for_qsf value =
  if String.exists value ~f:Char.is_whitespace then Printf.sprintf "%S" value else value
;;

module Optimisation_mode = struct
  type t =
    | Balanced
    | High_performance_effort
    | Aggressive_performance
    | Aggressive_area
    | High_power_effort
    | Aggressive_power
  [@@deriving sexp_of, equal, enumerate]

  let to_qsf_value t =
    value_for_qsf
      (match t with
       | Balanced -> "BALANCED"
       | High_performance_effort -> "HIGH PERFORMANCE EFFORT"
       | Aggressive_performance -> "AGGRESSIVE PERFORMANCE"
       | Aggressive_area -> "AGGRESSIVE AREA"
       | High_power_effort -> "HIGH POWER EFFORT"
       | Aggressive_power -> "AGGRESSIVE POWER")
  ;;
end

module Fitter_effort = struct
  type t =
    | Auto
    | Standard
  [@@deriving sexp_of, equal, enumerate]

  let to_qsf_value t =
    value_for_qsf
      (match t with
       | Auto -> "AUTO FIT"
       | Standard -> "STANDARD FIT")
  ;;
end

let on_off enabled = if enabled then "ON" else "OFF"

let optimisation_mode mode =
  Build_inputs.global_assignment
    ~name:"OPTIMIZATION_MODE"
    ~value:(Optimisation_mode.to_qsf_value mode)
;;

let fitter_effort effort =
  Build_inputs.global_assignment
    ~name:"FITTER_EFFORT"
    ~value:(Fitter_effort.to_qsf_value effort)
;;

let register_retiming enabled =
  Build_inputs.global_assignment
    ~name:"PHYSICAL_SYNTHESIS_REGISTER_RETIMING"
    ~value:(on_off enabled)
;;

(* The two remaining physical synthesis options of Quartus Prime Lite 18.1. Retiming has
   its own argument because it is the one that moves registers across logic and so changes
   what the timing report is analysing. *)
let physical_synthesis enabled =
  Build_inputs.concat
    [ Build_inputs.global_assignment
        ~name:"PHYSICAL_SYNTHESIS_COMBO_LOGIC"
        ~value:(on_off enabled)
    ; Build_inputs.global_assignment
        ~name:"PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION"
        ~value:(on_off enabled)
    ]
;;

let auto_global_clock enabled =
  Build_inputs.global_assignment ~name:"AUTO_GLOBAL_CLOCK" ~value:(on_off enabled)
;;

let to_build_inputs
      ?optimisation_mode:mode
      ?fitter_effort:effort
      ?register_retiming:retiming
      ?physical_synthesis:synthesis
      ?auto_global_clock:global_clock
      ?seed:placement_seed
      ()
  =
  Build_inputs.concat
    (List.filter_opt
       [ Option.map mode ~f:optimisation_mode
       ; Option.map effort ~f:fitter_effort
       ; Option.map retiming ~f:register_retiming
       ; Option.map synthesis ~f:physical_synthesis
       ; Option.map global_clock ~f:auto_global_clock
       ; Option.map placement_seed ~f:Build_inputs.seed
       ])
;;
