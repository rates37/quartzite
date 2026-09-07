(* report.ml *)
open! Core

type resources =
  { logic_elements : int
  ; registers : int
  ; memory_bits : int
  ; multipliers : int
  ; pins : int
  ; plls : int
  }
[@@deriving sexp_of, equal]

type timing =
  { clock : string
  ; fmax_mhz : float
  ; restricted_fmax_mhz : float
  ; setup_slack_ns : float
  ; hold_slack_ns : float
  }
[@@deriving sexp_of, equal]

type t =
  { resources : resources
  ; timing : timing list
  ; unconstrained_paths : string list
  ; critical_warnings : string list
  ; (* Kept so [to_string_hum] can show which corner a slack came from. The [timing]
       records above only carry the worst. *)
    slacks_by_corner : (string * (string * float option * float option) list) list
  ; messages : Quartus_message.t list
  }

let resources t = t.resources
let timing t = t.timing
let unconstrained_paths t = t.unconstrained_paths
let critical_warnings t = t.critical_warnings
let messages t = t.messages

let messages_at_least t severity =
  List.filter t.messages ~f:(fun message ->
    Quartus_message.compare_severity message.severity severity >= 0)
;;

(* Every Quartus report is made of tables that look like

     +-------+-------+
     ; Title         ;
     +-------+-------+
     ; Clock ; Slack ;
     +-------+-------+
     ; clk50 ; 15.418;
     +-------+-------+

   A title row is a single cell; anything with more is a header or data. Rather than
   regex each field out of the file, parse the tables once and look rows up. *)
module Table = struct
  type t =
    { title : string
    ; headers : string list
    ; rows : string list list
    }

  let is_rule line =
    let line = String.strip line in
    (not (String.is_empty line))
    && String.for_all line ~f:(fun c -> Char.equal c '+' || Char.equal c '-')
  ;;

  let cells line =
    let line = String.strip line in
    match String.chop_prefix line ~prefix:";" with
    | None -> None
    | Some rest ->
      let rest = Option.value (String.chop_suffix rest ~suffix:";") ~default:rest in
      Some (String.split rest ~on:';' |> List.map ~f:String.strip)
  ;;

  let parse text =
    let lines = String.split_lines text in
    let tables = ref [] in
    let current = ref None in
    let flush () =
      Option.iter !current ~f:(fun table ->
        tables := { table with rows = List.rev table.rows } :: !tables);
      current := None
    in
    List.iter lines ~f:(fun line ->
      if is_rule line
      then ()
      else (
        match cells line with
        | None ->
          (* Prose between tables ends whatever we were in. *)
          flush ()
        | Some cells ->
          (match !current, cells with
           | None, [ title ] -> current := Some { title; headers = []; rows = [] }
           | None, _ -> ()
           | Some table, _ ->
             if List.is_empty table.headers
             then current := Some { table with headers = cells }
             else current := Some { table with rows = cells :: table.rows })));
    flush ();
    List.rev !tables
  ;;

  let find tables ~title =
    List.find tables ~f:(fun t -> String.equal (String.strip t.title) title)
  ;;

  let find_suffix tables ~suffix =
    List.filter tables ~f:(fun t -> String.is_suffix (String.strip t.title) ~suffix)
  ;;
end

(* "113 / 49,760 ( < 1 % )" and "47" -> 113 and 47 respectively. *)
let leading_int text =
  let digits =
    String.strip text
    |> String.take_while ~f:(fun c -> Char.is_digit c || Char.equal c ',')
    |> String.filter ~f:Char.is_digit
  in
  if String.is_empty digits then None else Int.of_string_opt digits
;;

(* "218.25 MHz" -> 218.25 *)
let leading_float text =
  let text = String.strip text in
  let number =
    String.take_while text ~f:(fun c ->
      Char.is_digit c || Char.equal c '.' || Char.equal c '-')
  in
  Float.of_string_opt number
;;

let two_column_lookup table ~keys =
  List.find_map keys ~f:(fun key ->
    List.find_map table.Table.rows ~f:(function
      | name :: value :: _ when String.equal (String.strip name) key -> leading_int value
      | _ -> None))
;;

let parse_resources tables =
  match Table.find tables ~title:"Fitter Summary" with
  | None -> Or_error.error_string "No Fitter Summary table in the fitter report"
  | Some summary ->
    let get keys = Option.value (two_column_lookup summary ~keys) ~default:0 in
    Ok
      { (* Families disagree on what to call the basic logic unit. *)
        logic_elements =
          get
            [ "Total logic elements"
            ; "Logic utilization (in ALMs)"
            ; "Total combinational functions"
            ]
      ; registers = get [ "Total registers"; "Dedicated logic registers" ]
      ; memory_bits = get [ "Total memory bits"; "Total block memory bits" ]
      ; multipliers =
          get
            [ "Embedded Multiplier 9-bit elements"
            ; "Total DSP Blocks"
            ; "Total DSP Blocks (18-bit)"
            ]
      ; pins = get [ "Total pins" ]
      ; plls = get [ "Total PLLs" ]
      }
;;

(* Table titles are "<corner> Model Fmax Summary" and so on. *)
let corner_of title ~suffix =
  String.chop_suffix (String.strip title) ~suffix
  |> Option.map ~f:(fun corner -> String.strip corner)
;;

let column headers row ~name =
  match List.findi headers ~f:(fun _ header -> String.equal header name) with
  | None -> None
  | Some (index, _) -> List.nth row index
;;

let parse_timing tables =
  let collect ~suffix ~f =
    Table.find_suffix tables ~suffix
    |> List.concat_map ~f:(fun (table : Table.t) ->
      let corner = Option.value (corner_of table.title ~suffix) ~default:table.title in
      List.filter_map table.rows ~f:(fun row -> f ~corner ~headers:table.headers ~row))
  in
  let fmax =
    collect ~suffix:"Model Fmax Summary" ~f:(fun ~corner ~headers ~row ->
      match
        ( column headers row ~name:"Clock Name"
        , column headers row ~name:"Fmax"
        , column headers row ~name:"Restricted Fmax" )
      with
      | Some clock, Some fmax, Some restricted ->
        Option.both (leading_float fmax) (leading_float restricted)
        |> Option.map ~f:(fun (fmax, restricted) -> corner, clock, fmax, restricted)
      | _ -> None)
  in
  let slacks kind =
    collect
      ~suffix:("Model " ^ kind ^ " Summary")
      ~f:(fun ~corner ~headers ~row ->
        match column headers row ~name:"Clock", column headers row ~name:"Slack" with
        | Some clock, Some slack ->
          leading_float slack |> Option.map ~f:(fun slack -> corner, clock, slack)
        | _ -> None)
  in
  let setup = slacks "Setup" in
  let hold = slacks "Hold" in
  let clocks =
    List.concat
      [ List.map fmax ~f:(fun (_, clock, _, _) -> clock)
      ; List.map setup ~f:(fun (_, clock, _) -> clock)
      ; List.map hold ~f:(fun (_, clock, _) -> clock)
      ]
    |> List.dedup_and_sort ~compare:String.compare
  in
  let worst entries clock =
    List.filter_map entries ~f:(fun (_, c, slack) ->
      Option.some_if (String.equal c clock) slack)
    |> List.min_elt ~compare:Float.compare
  in
  let timing =
    List.map clocks ~f:(fun clock ->
      (* Fmax is quoted at the slow, hot corner by convention. Fall back to whatever the
         report has if that model is missing. *)
      let for_clock = List.filter fmax ~f:(fun (_, c, _, _) -> String.equal c clock) in
      let chosen =
        List.find for_clock ~f:(fun (corner, _, _, _) ->
          String.is_substring corner ~substring:"85C")
        |> Option.first_some (List.hd for_clock)
      in
      { clock
      ; fmax_mhz = Option.value_map chosen ~default:Float.nan ~f:(fun (_, _, f, _) -> f)
      ; restricted_fmax_mhz =
          Option.value_map chosen ~default:Float.nan ~f:(fun (_, _, _, r) -> r)
      ; setup_slack_ns = Option.value (worst setup clock) ~default:Float.nan
      ; hold_slack_ns = Option.value (worst hold clock) ~default:Float.nan
      })
  in
  let corners =
    List.map setup ~f:(fun (corner, _, _) -> corner)
    @ List.map hold ~f:(fun (corner, _, _) -> corner)
    |> List.dedup_and_sort ~compare:String.compare
    |> List.map ~f:(fun corner ->
      ( corner
      , List.map clocks ~f:(fun clock ->
          let at entries =
            List.find_map entries ~f:(fun (co, c, slack) ->
              Option.some_if (String.equal co corner && String.equal c clock) slack)
          in
          clock, at setup, at hold) ))
  in
  timing, corners
;;

let parse_unconstrained tables =
  match Table.find tables ~title:"Unconstrained Paths Summary" with
  | None -> []
  | Some table ->
    List.filter_map table.rows ~f:(function
      | [ property; setup; hold ] ->
        let setup = Option.value (leading_int setup) ~default:0 in
        let hold = Option.value (leading_int hold) ~default:0 in
        if setup = 0 && hold = 0
        then None
        else Some (Printf.sprintf "%s (setup %d, hold %d)" property setup hold)
      | _ -> None)
;;

let parse_critical_warnings text =
  String.split_lines text
  |> List.filter ~f:(fun line -> String.is_prefix line ~prefix:"Critical Warning")
  |> List.map ~f:String.strip
  |> List.dedup_and_sort ~compare:String.compare
;;

let of_strings ~timing:timing_text ~fitter =
  let open Or_error.Let_syntax in
  let timing_tables = Table.parse timing_text in
  let%map resources = parse_resources (Table.parse fitter) in
  let timing, slacks_by_corner = parse_timing timing_tables in
  { resources
  ; timing
  ; unconstrained_paths = parse_unconstrained timing_tables
  ; critical_warnings =
      parse_critical_warnings timing_text @ parse_critical_warnings fitter
      |> List.dedup_and_sort ~compare:String.compare
  ; slacks_by_corner
  ; (* Messages come from the .qmsg files, which [of_strings] has not been given. *)
    messages = []
  }
;;

let find_report dir ~suffix =
  match Stdlib.Sys.readdir dir with
  | exception exn ->
    Or_error.error_s
      [%message "Cannot read the output directory" ~dir ~_:(Exn.to_string exn : string)]
  | entries ->
    (match
       Array.to_list entries
       |> List.filter ~f:(fun entry -> String.is_suffix entry ~suffix)
       |> List.sort ~compare:String.compare
     with
     | file :: _ -> Ok (Stdlib.Filename.concat dir file)
     | [] ->
       Or_error.error_s
         [%message
           "No such report in the output directory"
             ~dir
             ~looked_for:(suffix : string)
             ~hint:"has the project been compiled?"])
;;

let of_output_dir ?db_dir ?project dir =
  let open Or_error.Let_syntax in
  let%bind timing = find_report dir ~suffix:".sta.rpt" in
  let%bind fitter = find_report dir ~suffix:".fit.rpt" in
  let%bind t =
    of_strings ~timing:(In_channel.read_all timing) ~fitter:(In_channel.read_all fitter)
  in
  match db_dir with
  | None -> return t
  | Some db_dir ->
    let%map messages = Quartus_message.of_db_dir ?project db_dir in
    { t with messages }
;;

let assert_meets_timing t =
  let failures =
    List.concat_map t.timing ~f:(fun timing ->
      List.filter_map
        [ "setup", timing.setup_slack_ns; "hold", timing.hold_slack_ns ]
        ~f:(fun (kind, slack) ->
          (* NaN means the report had no such summary, which is not a violation. *)
          Option.some_if (Float.is_negative slack) (timing.clock, kind, slack)))
  in
  if not (List.is_empty failures)
  then
    raise_s
      [%message
        "Design does not meet timing"
          ~_:(failures : (string * string * float) list)
          ~worst_corner_per_clock:
            (t.slacks_by_corner
             : (string * (string * float option * float option) list) list)]
;;

let assert_no_unexpected_messages t ~allowed =
  let allowed = Int.Set.of_list allowed in
  let unexpected =
    messages_at_least t Warning
    |> List.filter ~f:(fun (message : Quartus_message.t) ->
      not (Set.mem allowed message.code))
  in
  if not (List.is_empty unexpected)
  then
    raise_s
      [%message
        "Quartus produced warnings that are not in the allowlist"
          ~_:(unexpected : Quartus_message.t list)
          ~codes:
            (List.map unexpected ~f:(fun message -> message.code)
             |> List.dedup_and_sort ~compare:Int.compare
             : int list)
          ~hint:
            "look each code up in Intel's message list, then either fix the design or \
             add the code to [~allowed] with a comment saying why it is acceptable"]
;;

let assert_fits_within t budget =
  let over =
    [ "logic elements", t.resources.logic_elements, budget.logic_elements
    ; "registers", t.resources.registers, budget.registers
    ; "memory bits", t.resources.memory_bits, budget.memory_bits
    ; "multipliers", t.resources.multipliers, budget.multipliers
    ; "pins", t.resources.pins, budget.pins
    ; "PLLs", t.resources.plls, budget.plls
    ]
    (* Zero means "no budget given" rather than "must use none of it", so that a caller can
       specify only the resources that matter to it. *)
    |> List.filter ~f:(fun (_, used, allowed) -> allowed > 0 && used > allowed)
  in
  if not (List.is_empty over)
  then
    raise_s
      [%message "Design does not fit within budget" ~_:(over : (string * int * int) list)]
;;

let to_string_hum t =
  let buffer = Buffer.create 512 in
  let line format = Printf.ksprintf (Buffer.add_string buffer) format in
  line "resources\n";
  line "  logic elements %d\n" t.resources.logic_elements;
  line "  registers      %d\n" t.resources.registers;
  line "  memory bits    %d\n" t.resources.memory_bits;
  line "  multipliers    %d\n" t.resources.multipliers;
  line "  pins           %d\n" t.resources.pins;
  line "  plls           %d\n" t.resources.plls;
  if not (List.is_empty t.timing)
  then (
    line "timing\n";
    List.iter t.timing ~f:(fun timing ->
      line
        "  %-10s fmax %.2f MHz (restricted %.2f), worst setup %.3f ns, worst hold %.3f ns\n"
        timing.clock
        timing.fmax_mhz
        timing.restricted_fmax_mhz
        timing.setup_slack_ns
        timing.hold_slack_ns);
    List.iter t.slacks_by_corner ~f:(fun (corner, clocks) ->
      List.iter clocks ~f:(fun (clock, setup, hold) ->
        let show = Option.value_map ~default:"-" ~f:(Printf.sprintf "%.3f") in
        line "    %-22s %-8s setup %-8s hold %s\n" corner clock (show setup) (show hold))));
  if not (List.is_empty t.unconstrained_paths)
  then (
    line "unconstrained\n";
    List.iter t.unconstrained_paths ~f:(fun path -> line "  %s\n" path));
  if not (List.is_empty t.critical_warnings)
  then (
    line "critical warnings\n";
    List.iter t.critical_warnings ~f:(fun warning -> line "  %s\n" warning));
  let warnings = messages_at_least t Warning in
  if not (List.is_empty warnings)
  then (
    line "messages\n";
    List.iter warnings ~f:(fun message ->
      line "  %s\n" (Quartus_message.to_string_hum message)));
  Buffer.contents buffer
;;
