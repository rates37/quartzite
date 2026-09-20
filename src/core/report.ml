(* report.ml *)
open! Core

type usage =
  { used : int
  ; available : int option
  }
[@@deriving sexp, equal]

type resources =
  { logic_elements : usage
  ; registers : usage
  ; memory_bits : usage
  ; multipliers : usage
  ; pins : usage
  ; plls : usage
  }
[@@deriving sexp, equal]

type timing =
  { clock : string
  ; fmax_mhz : float option
  ; restricted_fmax_mhz : float option
  ; setup_slack_ns : float option
  ; hold_slack_ns : float option
  }
[@@deriving sexp, equal]

type path =
  { clock : string
  ; corner : string
  ; kind : [ `Setup | `Hold ]
  ; from_ : string
  ; to_ : string
  ; slack_ns : float
  }
[@@deriving sexp_of, equal]

type entity_usage =
  { entity : string
  ; logic_elements : int
  ; registers : int
  ; memory_bits : int
  }
[@@deriving sexp_of, equal]

type pin_assignment =
  { name : string
  ; location : string
  ; direction : string
  ; io_standard : Io_standard.t option
  ; io_bank : string option
  ; user_assigned : bool
  }
[@@deriving sexp_of, equal]

type t =
  { resources : resources
  ; timing : timing list
  ; paths : path list
  ; usage_by_entity : entity_usage list
  ; pin_assignments : pin_assignment list
  ; unconstrained_paths : string list
  ; (* The critical warnings scraped out of the report text, used only when no db/ was
       read and [messages] is therefore empty. *)
    scraped_critical_warnings : Quartus_message.t list
  ; (* Kept so [to_string_hum] can show which corner a slack came from. The [timing]
       records above only carry the worst. *)
    slacks_by_corner : (string * (string * float option * float option) list) list
  ; messages : Quartus_message.t list
  ; (* Where the report came from, so an assertion about something the report does not
       contain can say which files were checked. *)
    sources : string list
  }

(* A large design has thousands of paths in the report and it's unlikely to read
   past the first few. *)
let default_path_count = 5
let resources t = t.resources
let timing t = t.timing
let usage_by_entity t = t.usage_by_entity
let pin_assignments t = t.pin_assignments
let unconstrained_paths t = t.unconstrained_paths

(* Worst first, and only the first few. Both the accessor and the timing assertion want
   the same tightest-n of a list of paths. *)
let tightest ?(count = default_path_count) paths =
  List.sort paths ~compare:(fun a b -> Float.compare a.slack_ns b.slack_ns)
  |> fun paths -> List.take paths count
;;

let worst_paths ?count t = tightest ?count t.paths

(* A report parsed from text alone carries no structured messages, so the lines scraped
   out of the .rpt are all there is. They are never mixed with the structured ones: a
   critical warning appears in both. Reporting it twice is the defect this avoids. *)
let messages t =
  if List.is_empty t.messages then t.scraped_critical_warnings else t.messages
;;

let messages_at_least t severity =
  List.filter (messages t) ~f:(fun (message : Quartus_message.t) ->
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
      | name :: value :: _ when String.equal (String.strip name) key -> Some value
      | _ -> None))
;;

(* "113 / 49,760 ( < 1 % )" -> 113 out of 49,760, and "47" -> 47 out of nothing. The
   fitter writes a bare count for a resource it gives no total for, which is why the
   denominator is an option. *)
let usage_of_cell cell =
  match String.lsplit2 cell ~on:'/' with
  | None -> Option.map (leading_int cell) ~f:(fun used -> { used; available = None })
  | Some (used, available) ->
    Option.map (leading_int used) ~f:(fun used ->
      { used; available = leading_int available })
;;

let no_usage = { used = 0; available = None }

let parse_resources tables =
  match Table.find tables ~title:"Fitter Summary" with
  | None -> Or_error.error_string "No Fitter Summary table in the fitter report"
  | Some summary ->
    let get keys =
      two_column_lookup summary ~keys
      |> Option.bind ~f:usage_of_cell
      |> Option.value ~default:no_usage
    in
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
      ; fmax_mhz = Option.map chosen ~f:(fun (_, _, f, _) -> f)
      ; restricted_fmax_mhz = Option.map chosen ~f:(fun (_, _, _, r) -> r)
      ; setup_slack_ns = worst setup clock
      ; hold_slack_ns = worst hold clock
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

(* Path detail is reported one table per corner, per clock, per kind, titled
   "Slow 1200mV 85C Model Setup: 'clk50'". Quartus writes these only when
   TIMEQUEST_REPORT_WORST_CASE_TIMING_PATHS is on, which the generated .qsf
   must set. *)
let path_table_title title =
  let title = String.strip title in
  List.find_map
    [ `Setup, " Model Setup: "; `Hold, " Model Hold: " ]
    ~f:(fun (kind, marker) ->
      match String.substr_index title ~pattern:marker with
      | None -> None
      | Some index ->
        let corner = String.prefix title index in
        let clock =
          String.drop_prefix title (index + String.length marker)
          |> String.strip
          |> String.strip ~drop:(Char.equal '\'')
        in
        Some (corner, kind, clock))
;;

let parse_paths tables =
  List.concat_map tables ~f:(fun (table : Table.t) ->
    match path_table_title table.title with
    | None -> []
    | Some (corner, kind, clock) ->
      List.filter_map table.rows ~f:(fun row ->
        match
          ( column table.headers row ~name:"Slack"
          , column table.headers row ~name:"From Node"
          , column table.headers row ~name:"To Node" )
        with
        | Some slack, Some from_, Some to_ ->
          leading_float slack
          |> Option.map ~f:(fun slack_ns -> { clock; corner; kind; from_; to_; slack_ns })
        | _ -> None))
;;

let parse_usage_by_entity tables =
  match
    Table.find tables ~title:"Analysis & Synthesis Resource Utilization by Entity"
  with
  | None -> []
  | Some table ->
    List.filter_map table.rows ~f:(fun row ->
      let get names =
        List.find_map names ~f:(fun name -> column table.headers row ~name)
        |> Option.bind ~f:leading_int
        |> Option.value ~default:0
      in
      let entity =
        match column table.headers row ~name:"Full Hierarchy Name" with
        | Some name when not (String.is_empty (String.strip name)) ->
          Some (String.strip name)
        | _ ->
          (* The node column is indented to show depth and ends in a bar. A family whose
             report has no full-hierarchy column leaves this as the only name. *)
          column table.headers row ~name:"Compilation Hierarchy Node"
          |> Option.map ~f:(fun node ->
            String.strip node |> String.strip ~drop:(Char.equal '|'))
      in
      Option.map entity ~f:(fun entity ->
        { entity
        ; (* Families disagree on what to call the basic logic unit, as they do in the
             fitter summary. *)
          logic_elements =
            get [ "Combinational ALUTs"; "Logic Cells"; "Combinational Functions" ]
        ; registers = get [ "Dedicated Logic Registers"; "LC Registers"; "Registers" ]
        ; memory_bits = get [ "Memory Bits"; "M9K Bits" ]
        }))
;;

(* The .pin file is fixed columns separated by colons under a single header line, so
   it gets its own parser. *)
let pin_assignments_of_string text =
  let lines = String.split_lines text in
  let fields line = String.split line ~on:':' |> List.map ~f:String.strip in
  match
    List.findi lines ~f:(fun _ line ->
      String.is_prefix (String.strip line) ~prefix:"Pin Name/Usage")
  with
  | None -> []
  | Some (header_index, header) ->
    let headers = fields header in
    let width = List.length headers in
    let get row ~name =
      match column headers row ~name with
      | None -> None
      | Some value -> if String.is_empty value then None else Some value
    in
    List.drop lines (header_index + 1)
    |> List.filter_map ~f:(fun line ->
      let row = fields line in
      if List.length row <> width
      then None
      else
        get row ~name:"Pin Name/Usage"
        |> Option.map ~f:(fun name ->
          { name
          ; location = Option.value (get row ~name:"Location") ~default:""
          ; direction = Option.value (get row ~name:"Dir.") ~default:""
          ; io_standard =
              get row ~name:"I/O Standard" |> Option.map ~f:Io_standard.of_qsf_string
          ; io_bank = get row ~name:"I/O Bank"
          ; user_assigned =
              (match get row ~name:"User Assignment" with
               | Some value -> String.Caseless.equal value "Y"
               | None -> false)
          }))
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

(* Quartus repeats its messages as plain lines at the top of each .rpt, spelled
   "Critical Warning (169026): I/O bank 7 ...". The code comes out of that prefix; the
   tool and the symbolic name are not in the text, so they stay empty. *)
let parse_critical_warnings text =
  String.split_lines text
  |> List.filter ~f:(fun line -> String.is_prefix line ~prefix:"Critical Warning")
  |> List.map ~f:String.strip
  |> List.dedup_and_sort ~compare:String.compare
  |> List.map ~f:(fun line ->
    let code, text =
      match String.lsplit2 line ~on:':' with
      | None -> 0, line
      | Some (prefix, text) ->
        (match
           String.chop_prefix prefix ~prefix:"Critical Warning ("
           |> Option.bind ~f:(String.chop_suffix ~suffix:")")
           |> Option.bind ~f:Int.of_string_opt
         with
         | Some code -> code, String.strip text
         (* A line Quartus wrote without a code in it. Keep the whole line as the text
            rather than losing the part before the colon. *)
         | None -> 0, line)
    in
    { Quartus_message.severity = Critical_warning; code; symbol = ""; tool = ""; text })
;;

let no_resources =
  { logic_elements = no_usage
  ; registers = no_usage
  ; memory_bits = no_usage
  ; multipliers = no_usage
  ; pins = no_usage
  ; plls = no_usage
  }
;;

let of_strings ?map ?pin ?fitter ~timing:timing_text () =
  let open Or_error.Let_syntax in
  let timing_tables = Table.parse timing_text in
  (* No fitter report means nothing placed the design this time round, so every resource
     is absent rather than zero. The resource assertions raise on that. *)
  let%map resources =
    match fitter with
    | None -> Ok no_resources
    | Some fitter -> parse_resources (Table.parse fitter)
  in
  let timing, slacks_by_corner = parse_timing timing_tables in
  { resources
  ; timing
  ; paths = parse_paths timing_tables
  ; usage_by_entity =
      Option.value_map map ~default:[] ~f:(fun map ->
        parse_usage_by_entity (Table.parse map))
  ; pin_assignments = Option.value_map pin ~default:[] ~f:pin_assignments_of_string
  ; unconstrained_paths = parse_unconstrained timing_tables
  ; scraped_critical_warnings =
      parse_critical_warnings timing_text
      @ Option.value_map fitter ~default:[] ~f:parse_critical_warnings
      |> List.dedup_and_sort ~compare:Quartus_message.compare
  ; slacks_by_corner
  ; (* Messages come from the .qmsg files, which [of_strings] has not been given. *)
    messages = []
  ; sources = [ "the strings passed to [of_strings]" ]
  }
;;

let find_report ?project dir ~suffix =
  match Stdlib.Sys.readdir dir with
  | exception exn ->
    Or_error.error_s
      [%message "Cannot read the output directory" ~dir ~_:(Exn.to_string exn : string)]
  | entries ->
    let found =
      Array.to_list entries
      |> List.filter ~f:(fun entry -> String.is_suffix entry ~suffix)
      |> List.sort ~compare:String.compare
    in
    let missing ~looked_for =
      Or_error.error_s
        [%message
          "No such report in the output directory"
            ~dir
            ~(looked_for : string)
            ~(found : string list)
            ~hint:"has the project been compiled?"]
    in
    (match project with
     | Some project ->
       let wanted = project ^ suffix in
       if List.mem found wanted ~equal:String.equal
       then Ok (Stdlib.Filename.concat dir wanted)
       else missing ~looked_for:wanted
     | None ->
       (match found with
        | [ file ] -> Ok (Stdlib.Filename.concat dir file)
        | [] -> missing ~looked_for:("*" ^ suffix)
        | several ->
          Or_error.error_s
            [%message
              "More than one project has written this report to the output directory"
                ~dir
                ~looked_for:("*" ^ suffix : string)
                ~found:(several : string list)
                ~hint:"pass [~project] to say which one to read"]))
;;

(* [fitter] is the .fit.rpt when the caller requires one, and [None] when a missing one is
   allowed to leave the resource figures empty. *)
let read_output_dir ?db_dir ?project dir ~timing ~fitter =
  let open Or_error.Let_syntax in
  let find_report = find_report ?project in
  (* The synthesis report and the pin-out file are not required. A directory holding only
     what the timing analyser and the fitter wrote still parses. *)
  let optional suffix =
    find_report dir ~suffix |> Or_error.ok |> Option.map ~f:In_channel.read_all
  in
  let%bind t =
    of_strings
      ?map:(optional ".map.rpt")
      ?pin:(optional ".pin")
      ?fitter:(Option.map fitter ~f:In_channel.read_all)
      ~timing:(In_channel.read_all timing)
      ()
  in
  let t = { t with sources = timing :: Option.to_list fitter } in
  match db_dir with
  | None -> return t
  | Some db_dir ->
    let%map messages = Quartus_message.of_db_dir ?project db_dir in
    { t with messages }
;;

let of_output_dir ?db_dir ?project dir =
  let open Or_error.Let_syntax in
  let%bind timing = find_report ?project dir ~suffix:".sta.rpt" in
  let%bind fitter = find_report ?project dir ~suffix:".fit.rpt" in
  read_output_dir ?db_dir ?project dir ~timing ~fitter:(Some fitter)
;;

let timing_of_output_dir ?db_dir ?project dir =
  let open Or_error.Let_syntax in
  let%bind timing = find_report ?project dir ~suffix:".sta.rpt" in
  let fitter = find_report ?project dir ~suffix:".fit.rpt" |> Or_error.ok in
  read_output_dir ?db_dir ?project dir ~timing ~fitter
;;

(* An analysis that produced nothing passes every check made of its results, which is the
   failure this module exists to catch. *)
let assert_meets_timing t =
  if List.is_empty t.timing
  then
    raise_s
      [%message
        "The timing report has no clocks in it, so nothing was analysed"
          ~read:(t.sources : string list)
          ~hint:
            "check that the .sdc constrains a clock the design actually has, and that \
             the timing analyser ran to completion"];
  let slacks timing = [ "setup", timing.setup_slack_ns; "hold", timing.hold_slack_ns ] in
  let missing =
    List.concat_map t.timing ~f:(fun timing ->
      slacks timing
      |> List.filter_map ~f:(fun (kind, slack) ->
        Option.some_if (Option.is_none slack) (timing.clock, kind)))
  in
  if not (List.is_empty missing)
  then
    raise_s
      [%message
        "The timing report has a clock with no slack summary, so that check was never \
         made"
          ~(missing : (string * string) list)
          ~read:(t.sources : string list)
          ~hint:
            "the analyser reports a clock without a summary when it found no path to \
             analyse for that check"];
  let failures =
    List.concat_map t.timing ~f:(fun timing ->
      slacks timing
      |> List.filter_map ~f:(fun (kind, slack) ->
        match slack with
        | Some slack when Float.is_negative slack -> Some (timing.clock, kind, slack)
        | _ -> None))
  in
  if not (List.is_empty failures)
  then (
    let field name sexp = Sexp.List [ Sexp.Atom name; sexp ] in
    let violating =
      tightest (List.filter t.paths ~f:(fun path -> Float.is_negative path.slack_ns))
    in
    raise_s
      (Sexp.List
         ([ Sexp.Atom "Design does not meet timing"
          ; [%sexp (failures : (string * string * float) list)]
          ]
          (* The paths are only there if the report carried the per-path panels, so the
             field is left out rather than shown empty. *)
          @ (match violating with
             | [] -> []
             | paths -> [ field "worst_paths" [%sexp (paths : path list)] ])
          @ [ field
                "worst_corner_per_clock"
                [%sexp
                  (t.slacks_by_corner
                   : (string * (string * float option * float option) list) list)]
            ])))
;;

let assert_fully_constrained t =
  if not (List.is_empty t.unconstrained_paths)
  then
    raise_s
      [%message
        "The timing analyser left part of the design unconstrained"
          ~_:(t.unconstrained_paths : string list)
          ~read:(t.sources : string list)
          ~hint:
            "an unconstrained path is not analysed at all, so timing closure says \
             nothing about it; constrain it in the .sdc or false-path it deliberately"]
;;

(* A message a rule promoted is reported with that rule's reason, so the build log says
   which decision failed the build rather than only which message did. *)
type violation =
  { message : Quartus_message.t
  ; promoted_because : string option [@sexp.option]
  }
[@@deriving sexp_of]

let assert_messages_allowed messages ~policy =
  let unexpected =
    Message_policy.violations policy messages
    |> List.map ~f:(fun (message, promoted_because) -> { message; promoted_because })
  in
  if not (List.is_empty unexpected)
  then
    raise_s
      [%message
        "Quartus produced messages the policy fails on"
          ~_:(unexpected : violation list)
          ~codes:
            (List.map unexpected ~f:(fun { message; _ } -> message.code)
             |> List.dedup_and_sort ~compare:Int.compare
             : int list)
          ~hint:
            "look each code up in Intel's message list, then either fix the design or \
             add a [Message_policy.allow] rule for it saying why it is acceptable"]
;;

let assert_no_unexpected_messages t ~policy =
  (* Every message is judged, not only the warnings: a [Message_policy.error] rule fails
     on an informational code, which filtering first would hide. *)
  assert_messages_allowed (messages t) ~policy
;;

(* 1677312 -> "1,677,312", the way the fitter writes its own totals. *)
let with_thousands_separators n =
  let digits = Int.to_string n in
  let length = String.length digits in
  String.foldi digits ~init:"" ~f:(fun index text c ->
    let separate =
      index > 0 && (length - index) % 3 = 0 && Char.is_digit digits.[index - 1]
    in
    text ^ (if separate then "," else "") ^ String.of_char c)
;;

(* Quartus rounds to whole per cent and writes "< 1 %" for a usage below one, so a printed
   report can be compared with the fitter's own line. *)
let percentage ~used ~available =
  let fraction = Float.of_int used /. Float.of_int available in
  if used > 0 && Float.(fraction < 0.01)
  then "< 1%"
  else Printf.sprintf "%.0f%%" (fraction *. 100.)
;;

let usage_to_string { used; available } =
  match available with
  | Some available when available > 0 ->
    Printf.sprintf
      "%s / %s (%s)"
      (with_thousands_separators used)
      (with_thousands_separators available)
      (percentage ~used ~available)
  | _ -> with_thousands_separators used
;;

(* The one list pairing a resource with its name, the report's figure and the same field
   of a capacity. Printing, both budget checks and the capacity comparison all walk it, so
   a resource cannot be covered by one of them and missed by another. *)
let fields =
  [ ( "logic elements"
    , (fun (r : resources) -> r.logic_elements)
    , fun (c : Capacity.t) -> c.logic_elements )
  ; ("registers", (fun r -> r.registers), fun c -> c.registers)
  ; ("memory bits", (fun r -> r.memory_bits), fun c -> c.memory_bits)
  ; ("multipliers", (fun r -> r.multipliers), fun c -> c.multipliers)
  ; ("pins", (fun r -> r.pins), fun c -> c.pins)
  ; ("plls", (fun r -> r.plls), fun c -> c.plls)
  ]
;;

let resource_fields =
  List.map fields ~f:(fun (name, of_resources, _) -> name, of_resources)
;;

let assert_fits_within t (budget : Capacity.t) =
  let over =
    List.filter_map fields ~f:(fun (name, of_resources, of_capacity) ->
      let used = (of_resources t.resources).used in
      let allowed = of_capacity budget in
      (* Zero means "no budget given" rather than "must use none of it", so that a caller
         can specify only the resources that matter to it. *)
      Option.some_if (allowed > 0 && used > allowed) (name, used, allowed))
  in
  if not (List.is_empty over)
  then
    raise_s
      [%message "Design does not fit within budget" ~_:(over : (string * int * int) list)]
;;

let assert_fits_within_fraction t ~fraction =
  if Float.(fraction <= 0. || fraction > 1.)
  then
    raise_s
      [%message
        "A fraction of the part is between 0 and 1"
          ~given:(fraction : float)
          ~hint:"0.9 means 90 per cent of each resource the fit report gives a total for"];
  let checked =
    List.filter_map fields ~f:(fun (name, of_resources, _) ->
      let { used; available } = of_resources t.resources in
      Option.bind available ~f:(fun available ->
        Option.some_if (available > 0) (name, used, available)))
  in
  (* A check made against nothing passes, which for a report whose fitter summary did not
     parse would hide the design being over budget entirely. *)
  if List.is_empty checked
  then
    raise_s
      [%message
        "The fitter report gives no capacity for any resource, so nothing was checked"
          ~read:(t.sources : string list)
          ~hint:
            "the Fitter Summary writes each figure as \"used / available\"; check that \
             the report is a fitter report and that it parsed"];
  let over =
    List.filter_map checked ~f:(fun (name, used, available) ->
      Option.some_if
        Float.(of_int used > of_int available * fraction)
        (name, used, available))
  in
  if not (List.is_empty over)
  then
    raise_s
      [%message
        "Design uses more of the part than allowed"
          ~allowed:(Printf.sprintf "%.1f%% of each resource" (fraction *. 100.) : string)
          ~_:(over : (string * int * int) list)]
;;

type disagreement =
  { resource : string
  ; declared : int
  ; fitter_reported : int
  }
[@@deriving sexp_of]

let assert_capacity_matches t (capacity : Capacity.t) =
  let compared =
    List.filter_map fields ~f:(fun (name, of_resources, of_capacity) ->
      let declared = of_capacity capacity in
      (* A zero on either side is "no number", not a disagreement: the fitter prints no
         total for registers, and a device module need not declare every resource. *)
      Option.bind (of_resources t.resources).available ~f:(fun reported ->
        Option.some_if
          (declared > 0 && reported > 0)
          { resource = name; declared; fitter_reported = reported }))
  in
  if List.is_empty compared
  then
    raise_s
      [%message
        "Nothing in the fitter report and the declared capacity could be compared"
          ~read:(t.sources : string list)
          ~hint:
            "either the report carries no totals or the device declares none, so this \
             check confirmed nothing"];
  let differing =
    List.filter compared ~f:(fun { declared; fitter_reported; _ } ->
      declared <> fitter_reported)
  in
  if not (List.is_empty differing)
  then
    raise_s
      [%message
        "The device declares a different capacity from the one the fitter reported"
          ~_:(differing : disagreement list)
          ~read:(t.sources : string list)
          ~hint:
            "the fitter is right about the part it fitted; correct the device module, \
             which is where the numbers a design is checked against before a compile \
             come from"]
;;

type pin_problem =
  | Not_assigned
  | Placed_elsewhere of
      { asked : string
      ; placed : string
      }
  | Wrong_io_standard of
      { asked : Io_standard.t
      ; placed : Io_standard.t option
      }
[@@deriving sexp_of]

let assert_pins_honoured t pins =
  if List.is_empty t.pin_assignments
  then
    raise_s
      [%message
        "No pin-out file was read, so nothing about the placement can be checked"
          ~hint:
            "point [of_output_dir] at an output directory containing <project>.pin, or \
             pass ~pin to [of_strings]"];
  let placed =
    List.filter_map t.pin_assignments ~f:(fun assignment ->
      Option.some_if
        assignment.user_assigned
        (String.lowercase assignment.name, assignment))
    |> String.Map.of_alist_reduce ~f:(fun _ later -> later)
  in
  let problems =
    List.filter_map pins ~f:(fun (pin : Pin.t) ->
      let name = Pin.name pin in
      let problem =
        match Map.find placed (String.lowercase name) with
        | None -> Some Not_assigned
        | Some assignment ->
          let asked = Pin.normalise_location pin.location in
          let placed = Pin.normalise_location assignment.location in
          if not (String.equal asked placed)
          then Some (Placed_elsewhere { asked; placed })
          else if
            not
              (Option.value_map
                 assignment.io_standard
                 ~default:false
                 ~f:(Io_standard.equal pin.io_standard))
          then
            Some
              (Wrong_io_standard
                 { asked = pin.io_standard; placed = assignment.io_standard })
          else None
      in
      Option.map problem ~f:(fun problem -> name, problem))
  in
  if not (List.is_empty problems)
  then
    raise_s
      [%message
        "Quartus did not honour every pin assignment"
          ~_:(problems : (string * pin_problem) list)
          ~hint:
            "a pin reported as [Not_assigned] names a port that is not in the generated \
             Verilog, either because the design does not drive it or because the name \
             differs"]
;;

let to_string_hum ?policy t =
  let buffer = Buffer.create 512 in
  let line format = Printf.ksprintf (Buffer.add_string buffer) format in
  line "resources\n";
  List.iter fields ~f:(fun (name, of_resources, _) ->
    line "  %-14s %s\n" name (usage_to_string (of_resources t.resources)));
  let show ~decimals =
    Option.value_map ~default:"-" ~f:(Printf.sprintf "%.*f" decimals)
  in
  if not (List.is_empty t.timing)
  then (
    line "timing\n";
    List.iter t.timing ~f:(fun timing ->
      line
        "  %-10s fmax %s MHz (restricted %s), worst setup %s ns, worst hold %s ns\n"
        timing.clock
        (show ~decimals:2 timing.fmax_mhz)
        (show ~decimals:2 timing.restricted_fmax_mhz)
        (show ~decimals:3 timing.setup_slack_ns)
        (show ~decimals:3 timing.hold_slack_ns));
    List.iter t.slacks_by_corner ~f:(fun (corner, clocks) ->
      List.iter clocks ~f:(fun (clock, setup, hold) ->
        let show = show ~decimals:3 in
        line "    %-22s %-8s setup %-8s hold %s\n" corner clock (show setup) (show hold))));
  (match worst_paths t with
   | [] -> ()
   | paths ->
     line "worst paths\n";
     List.iter paths ~f:(fun path ->
       line
         "  %-5s %-8s %8.3f ns  %s -> %s  (%s)\n"
         (match path.kind with
          | `Setup -> "setup"
          | `Hold -> "hold")
         path.clock
         path.slack_ns
         path.from_
         path.to_
         path.corner));
  (match t.usage_by_entity with
   | [] -> ()
   | entities ->
     line "area by entity\n";
     List.iter entities ~f:(fun entity ->
       line
         "  %-40s %5d logic, %5d registers, %6d memory bits\n"
         entity.entity
         entity.logic_elements
         entity.registers
         entity.memory_bits));
  if not (List.is_empty t.unconstrained_paths)
  then (
    line "unconstrained\n";
    List.iter t.unconstrained_paths ~f:(fun path -> line "  %s\n" path));
  (* Critical warnings have no section of their own. They are in [messages_at_least
     Warning] whichever source the report came from, and printing them separately as well
     printed each one twice. *)
  let described =
    Message_policy.describe_all
      (Option.value policy ~default:Message_policy.empty)
      (messages t)
  in
  if not (List.is_empty described)
  then (
    line "messages\n";
    List.iter described ~f:(fun message -> line "  %s\n" message));
  Buffer.contents buffer
;;
