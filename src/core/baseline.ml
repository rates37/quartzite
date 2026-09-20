(* baseline.ml *)
open! Core

type t =
  { resources : Report.resources
  ; timing : Report.timing list
  }
[@@deriving sexp, equal]

let of_report report =
  { resources = Report.resources report; timing = Report.timing report }
;;

let hint = "write one with [quartzite report -dir DIR -save-baseline FILE]"

let load file =
  Or_error.try_with (fun () -> Sexp.load_sexp_conv_exn file t_of_sexp)
  |> Or_error.tag_s ~tag:[%message "Cannot read the baseline" file ~hint]
;;

let save t ~file =
  Or_error.try_with (fun () ->
    Out_channel.write_all file ~data:(Sexp.to_string_hum (sexp_of_t t) ^ "\n"))
  |> Or_error.tag_s ~tag:[%message "Cannot write the baseline" file]
;;

(* Quartus 18.1 gives the same figures for the same source at the same settings, so the
   tolerance is there for the edits between two baselines: an unrelated change moves the
   placement and takes Fmax a per cent or two with it, and a gate that fires on that
   gets turned off before it ever catches the drop worth catching. *)
let default_tolerance = 0.05

type quantity =
  | Count
  | Megahertz
  | Nanoseconds
[@@deriving sexp_of, equal]

type change =
  { figure : string
  ; quantity : quantity
  ; old_value : float option
  ; new_value : float option
  ; regression : string option
  }
[@@deriving sexp_of]

type comparison =
  { tolerance : float
  ; changes : change list
  }
[@@deriving sexp_of]

let decimals = function
  | Count -> 0
  | Megahertz -> 2
  | Nanoseconds -> 3
;;

let unit_suffix = function
  | Count -> ""
  | Megahertz -> " (MHz)"
  | Nanoseconds -> " (ns)"
;;

let moved ~old_value ~new_value ~tolerance ~direction =
  let tolerance = Printf.sprintf "%.1f%%" (tolerance *. 100.) in
  if Float.(old_value = 0.)
  then
    Printf.sprintf
      "the baseline figure is zero and this build's is not, tolerance %s"
      tolerance
  else
    Printf.sprintf
      "%.1f%% %s the baseline, tolerance %s"
      (Float.abs ((new_value -. old_value) /. old_value *. 100.))
      direction
      tolerance
;;

let regression_of quantity ~tolerance ~old_value ~new_value =
  match quantity, old_value, new_value with
  | Nanoseconds, _, _ | _, None, _ -> None
  | _, Some _, None -> Some "the new report carries no figure for this"
  | _, Some old_value, Some new_value ->
    (match quantity with
     | Nanoseconds -> None
     | Count ->
       Option.some_if
         Float.(new_value > old_value * (1. + tolerance))
         (moved ~old_value ~new_value ~tolerance ~direction:"above")
     | Megahertz ->
       Option.some_if
         Float.(new_value < old_value * (1. - tolerance))
         (moved ~old_value ~new_value ~tolerance ~direction:"below"))
;;

let change figure quantity ~tolerance ~old_value ~new_value =
  { figure
  ; quantity
  ; old_value
  ; new_value
  ; regression = regression_of quantity ~tolerance ~old_value ~new_value
  }
;;

let resource_changes ~old_ ~new_ ~tolerance =
  List.map Report.resource_fields ~f:(fun (name, of_resources) ->
    let used resources =
      Some (Float.of_int (of_resources resources : Report.usage).used)
    in
    change
      name
      Count
      ~tolerance
      ~old_value:(used old_.resources)
      ~new_value:(used new_.resources))
;;

let fmax_mhz (timing : Report.timing) =
  Option.first_some timing.restricted_fmax_mhz timing.fmax_mhz
;;

let clock_figures =
  [ "fmax", Megahertz, fmax_mhz
  ; ("setup slack", Nanoseconds, fun (t : Report.timing) -> t.setup_slack_ns)
  ; ("hold slack", Nanoseconds, fun (t : Report.timing) -> t.hold_slack_ns)
  ]
;;

let clock_changes ~old_ ~new_ ~tolerance =
  let find t clock =
    List.find t.timing ~f:(fun (timing : Report.timing) ->
      String.equal timing.clock clock)
  in
  let clocks t = List.map t.timing ~f:(fun (timing : Report.timing) -> timing.clock) in
  let added =
    List.filter (clocks new_) ~f:(fun clock ->
      not (List.mem (clocks old_) clock ~equal:String.equal))
  in
  List.concat_map
    (clocks old_ @ added)
    ~f:(fun clock ->
      List.map clock_figures ~f:(fun (name, quantity, of_timing) ->
        change
          (clock ^ " " ^ name)
          quantity
          ~tolerance
          ~old_value:(Option.bind (find old_ clock) ~f:of_timing)
          ~new_value:(Option.bind (find new_ clock) ~f:of_timing)))
;;

let differing_capacities ~old_ ~new_ =
  List.filter_map Report.resource_fields ~f:(fun (name, of_resources) ->
    match
      ( (of_resources old_.resources : Report.usage).available
      , (of_resources new_.resources : Report.usage).available )
    with
    | Some old_available, Some new_available when old_available <> new_available ->
      Some (name, old_available, new_available)
    | _ -> None)
;;

let diff ~old_ ~new_ ~tolerance =
  if Float.(tolerance < 0.)
  then
    Or_error.error_s
      [%message
        "A tolerance is a fraction of the baseline figure, so it cannot be negative"
          ~given:(tolerance : float)
          ~hint:"0.05 allows five per cent more of a resource and five per cent less Fmax"]
  else (
    match differing_capacities ~old_ ~new_ with
    | [] ->
      Ok
        { tolerance
        ; changes =
            resource_changes ~old_ ~new_ ~tolerance @ clock_changes ~old_ ~new_ ~tolerance
        }
    | differing ->
      Or_error.error_s
        [%message
          "The baseline was taken on a part of a different size"
            ~_:(differing : (string * int * int) list)
            ~hint])
;;

let regressions comparison =
  List.filter comparison.changes ~f:(fun change -> Option.is_some change.regression)
;;

let to_string_hum comparison =
  let buffer = Buffer.create 512 in
  let line format = Printf.ksprintf (Buffer.add_string buffer) format in
  let show quantity value =
    Option.value_map value ~default:"-" ~f:(Printf.sprintf "%.*f" (decimals quantity))
  in
  line "%-26s %12s %12s %12s\n" "figure" "baseline" "new" "delta";
  List.iter comparison.changes ~f:(fun change ->
    let delta =
      match change.old_value, change.new_value with
      | Some old_value, Some new_value ->
        Printf.sprintf "%+.*f" (decimals change.quantity) (new_value -. old_value)
      | _ -> "-"
    in
    line
      "%-26s %12s %12s %12s"
      (change.figure ^ unit_suffix change.quantity)
      (show change.quantity change.old_value)
      (show change.quantity change.new_value)
      delta;
    (match change.regression with
     | Some regression -> line "  regression: %s" regression
     | None ->
       (match change.quantity with
        | Nanoseconds -> line "  not gated"
        | Count | Megahertz -> ()));
    line "\n");
  (match regressions comparison with
   | [] ->
     line
       "no figure moved further than the tolerance of %.1f%% allows\n"
       (comparison.tolerance *. 100.)
   | [ _ ] -> line "1 figure regressed, marked above\n"
   | regressions -> line "%d figures regressed, marked above\n" (List.length regressions));
  Buffer.contents buffer
;;

let assert_no_regression comparison =
  match regressions comparison with
  | [] -> ()
  | regressions ->
    raise_s
      [%message
        "The build moved further from the baseline than the tolerance allows"
          ~_:(regressions : change list)
          ~hint:
            "if the change is meant, record the new figures with [quartzite report -dir \
             DIR -save-baseline FILE] and commit them with whatever caused them"]
;;
