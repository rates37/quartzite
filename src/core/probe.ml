open! Core
open Hardcaml

let primitive = "altsource_probe"
let max_width = 511

module Entry = struct
  type kind =
    | Probe
    | Source of { default : string }
  [@@deriving sexp, equal]

  type t =
    { name : string
    ; instance_id : string
    ; width : int
    ; kind : kind
    }
  [@@deriving sexp, equal]
end

let manifest_directory = "probes"
let manifest_file name = manifest_directory ^/ name ^ ".sexp"

(* Four characters (the most altsource_probe's instance_id holds). A hash of the name
   keeps the ID the same across builds. *)
let instance_id name =
  let alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ" in
  let hash = ref (String.hash name land 0x3FFF_FFFF) in
  String.init 4 ~f:(fun _ ->
    let c = alphabet.[!hash % 36] in
    hash := !hash / 36;
    c)
;;

let check_name name =
  if
    String.is_empty name
    || not
         (String.for_all name ~f:(fun c ->
            Char.is_alphanum c || Char.equal c '_' || Char.equal c '-'))
  then
    raise_s
      [%message
        "A probe or source name must be non-empty and use only letters, digits, _ and -"
          (name : string)
          ~hint:"the name is also the file name of its manifest entry"]
;;

let check_width name width =
  if width < 1 || width > max_width
  then
    raise_s
      [%message
        "A probe or source must be between 1 and 511 bits wide"
          (name : string)
          (width : int)
          ~hint:"split a wider value across several"]
;;

(* Two entries with one name have different instance names or widths so their files
   are different and [Build_inputs] raises naming the file. *)
let contribute (entry : Entry.t) =
  Build_inputs.contribute
    (Build_inputs.combine
       (Build_inputs.generated_file
          ~name:(manifest_file entry.name)
          ~contents:(Sexp.to_string_hum (Entry.sexp_of_t entry) ^ "\n"))
       (Build_inputs.sdc Sdc.jtag_pin_false_paths))
;;

let collecting : Signal.t list ref list ref = ref []

let keep signal =
  match !collecting with
  | [] -> ()
  | current :: _ -> current := signal :: !current
;;

let collect f =
  let current = ref [] in
  collecting := current :: !collecting;
  let finish () = collecting := List.tl_exn !collecting in
  match f () with
  | result ->
    finish ();
    result, List.rev !current
  | exception exn ->
    finish ();
    raise exn
;;

let parameters ~instance_id ~probe_width ~source_width ~default =
  [ Parameter.create ~name:"instance_id" ~value:(String instance_id)
  ; Parameter.create ~name:"probe_width" ~value:(Int probe_width)
  ; Parameter.create ~name:"source_width" ~value:(Int source_width)
  ; Parameter.create ~name:"source_initial_value" ~value:(String default)
  ; Parameter.create ~name:"enable_metastability" ~value:(String "YES")
  ; Parameter.create ~name:"sld_auto_instance_index" ~value:(String "YES")
  ; Parameter.create ~name:"sld_instance_index" ~value:(Int 0)
  ; Parameter.create ~name:"lpm_type" ~value:(String primitive)
  ]
;;

let hex_of_bits bits =
  Bits.to_constant bits |> Constant.to_hex_string ~signedness:Unsigned
;;

let probe ?instance scope ~clock ~name signal =
  check_name name;
  let width = Signal.width signal in
  check_width name width;
  let instance_id = instance_id name in
  contribute { name; instance_id; width; kind = Probe };
  if Scope.flatten_design scope
  then signal
  else (
    (* altsource_probe always has a source, so a probe has a one-bit one that is never
       written. It is the instance's only output and [collect] keeps it. *)
    let instantiation =
      Instantiation.create
        ()
        ~instance:(Option.value instance ~default:("probe_" ^ name))
        ~name:primitive
        ~parameters:
          (parameters ~instance_id ~probe_width:width ~source_width:1 ~default:"0")
        ~inputs:[ "probe", signal; "source_clk", clock; "source_ena", Signal.vdd ]
        ~outputs:[ "source", 1 ]
    in
    keep (Map.find_exn instantiation "source");
    signal)
;;

let source ?instance scope ~clock ~name ~default =
  check_name name;
  let width = Bits.width default in
  check_width name width;
  let instance_id = instance_id name in
  let default_hex = hex_of_bits default in
  contribute { name; instance_id; width; kind = Source { default = default_hex } };
  if Scope.flatten_design scope
  then Signal.of_constant (Bits.to_constant default)
  else (
    let instantiation =
      Instantiation.create
        ()
        ~instance:(Option.value instance ~default:("source_" ^ name))
        ~name:primitive
        ~parameters:
          (parameters
             ~instance_id
             ~probe_width:0
             ~source_width:width
             ~default:default_hex)
        ~inputs:[ "source_clk", clock; "source_ena", Signal.vdd ]
        ~outputs:[ "source", width ]
    in
    Map.find_exn instantiation "source")
;;

let read_manifest ~dir =
  let directory = dir ^/ manifest_directory in
  match Sys_unix.is_directory directory with
  | `No | `Unknown -> Ok []
  | `Yes ->
    Sys_unix.readdir directory
    |> Array.to_list
    |> List.filter ~f:(String.is_suffix ~suffix:".sexp")
    |> List.map ~f:(fun file ->
      Or_error.try_with (fun () ->
        Sexp.load_sexp_conv_exn (directory ^/ file) Entry.t_of_sexp)
      |> Or_error.tag ~tag:(directory ^/ file))
    |> Or_error.all
    |> Or_error.map
         ~f:(List.sort ~compare:(fun (a : Entry.t) b -> String.compare a.name b.name))
;;

let instance_id_of_service_path path =
  match String.rsplit2 path ~on:'_' with
  | Some (prefix, id) when String.is_substring prefix ~substring:"issp_" -> Some id
  | _ -> None
;;

let bits_of_hex ~width text =
  let text = String.strip text in
  let digits = String.chop_prefix text ~prefix:"0x" |> Option.value ~default:text in
  if String.is_empty digits || not (String.for_all digits ~f:Char.is_hex_digit)
  then Or_error.error_s [%message "Not a hex value" (text : string)]
  else
    Or_error.try_with (fun () ->
      Bits.of_constant (Constant.of_hex_string ~signedness:Unsigned ~width digits))
;;

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        12241
        ~because:
          "connectivity warnings on each altsource_probe's JTAG ports (raw_tck, tdi and \
           the rest), which the instance leaves unconnected and Quartus connects to the \
           JTAG hub"
    ]
;;

module Host = struct
  type instance =
    { entry : Entry.t
    ; claimed : string
    }

  type t =
    { console : System_console.t
    ; instances : instance String.Map.t
    }

  let library = "quartzite"

  (* "instance_index 0 source_width 8 probe_width 0 instance_name 9VH3" *)
  let widths info =
    let rec pairs = function
      | key :: value :: rest -> (key, value) :: pairs rest
      | _ -> []
    in
    let fields = pairs (System_console.parse_list info) in
    let find key =
      List.Assoc.find fields key ~equal:String.equal |> Option.map ~f:Int.of_string
    in
    find "probe_width", find "source_width"
  ;;

  let check_widths (entry : Entry.t) info =
    let probe_width, source_width = widths info in
    let expected_probe, expected_source =
      match entry.kind with
      | Probe -> entry.width, 1
      | Source _ -> 0, entry.width
    in
    if
      Option.equal Int.equal probe_width (Some expected_probe)
      && Option.equal Int.equal source_width (Some expected_source)
    then Ok ()
    else
      Or_error.error_s
        [%message
          "A probe or source on the board has a different width from the manifest"
            ~name:(entry.name : string)
            ~manifest_width:(entry.width : int)
            ~board:(info : string)
            ~hint:"rebuild and reprogram the board, or point ~dir at the build it runs"]
  ;;

  let open_instances console ~entries ~paths =
    let open Or_error.Let_syntax in
    let by_id =
      List.filter_map paths ~f:(fun path ->
        Option.map (instance_id_of_service_path path) ~f:(fun id -> id, path))
      |> String.Map.of_alist_multi
    in
    let%bind opened =
      List.map entries ~f:(fun (entry : Entry.t) ->
        match Map.find by_id entry.instance_id with
        | None | Some [] ->
          Or_error.error_s
            [%message
              "A probe or source in the manifest is not on the board"
                ~name:(entry.name : string)
                ~instance_id:(entry.instance_id : string)
                ~hint:
                  "rebuild and reprogram the board, or point ~dir at the build it runs"]
        | Some (_ :: _ :: _ as several) ->
          Or_error.error_s
            [%message
              "Two instances on the board share an ID"
                ~name:(entry.name : string)
                ~paths:(several : string list)
                ~hint:"two names hash to one ID. Rename one of them"]
        | Some [ path ] ->
          let%bind claimed =
            System_console.eval
              console
              (sprintf "claim_service issp %s %s" (System_console.brace path) library)
          in
          let%bind info =
            System_console.eval
              console
              ("issp_get_instance_info " ^ System_console.brace claimed)
          in
          let%map () = check_widths entry info in
          entry.name, { entry; claimed })
      |> Or_error.all
    in
    Ok (String.Map.of_alist_exn opened)
  ;;

  let connect ?on_output toolchain ~dir ?cable () =
    let open Or_error.Let_syntax in
    let%bind entries = read_manifest ~dir in
    let%bind () =
      if List.is_empty entries
      then
        Or_error.error_s
          [%message
            "This project has no probes or sources"
              (dir : string)
              ~hint:"pass the directory the design was emitted into"]
      else Ok ()
    in
    let%bind console = System_console.start ?on_output toolchain in
    let result =
      let%bind paths = System_console.eval console "get_service_paths issp" in
      let paths =
        System_console.parse_list paths
        |> List.filter ~f:(fun path ->
          match cable with
          | None -> true
          | Some cable -> String.is_substring path ~substring:cable)
      in
      let%map instances = open_instances console ~entries ~paths in
      { console; instances }
    in
    if Result.is_error result then System_console.close console;
    result
  ;;

  let close t =
    Map.iter t.instances ~f:(fun { claimed; _ } ->
      match
        System_console.eval
          t.console
          ("close_service issp " ^ System_console.brace claimed)
      with
      | Ok (_ : string) | Error _ -> ());
    System_console.close t.console
  ;;

  let list t = Map.keys t.instances

  let find t name =
    match Map.find t.instances name with
    | Some instance -> Ok instance
    | None ->
      Or_error.error_s
        [%message
          "No probe or source has this name" (name : string) ~names:(list t : string list)]
  ;;

  let get t name =
    let open Or_error.Let_syntax in
    let%bind { entry; claimed } = find t name in
    let command =
      match entry.kind with
      | Probe -> "issp_read_probe_data"
      | Source _ -> "issp_read_source_data"
    in
    let%bind reply =
      System_console.eval t.console (command ^ " " ^ System_console.brace claimed)
    in
    bits_of_hex ~width:entry.width reply
  ;;

  let set t name value =
    let open Or_error.Let_syntax in
    let%bind { entry; claimed } = find t name in
    match entry.kind with
    | Probe -> Or_error.error_s [%message "A probe cannot be written" (name : string)]
    | Source _ when Bits.width value <> entry.width ->
      Or_error.error_s
        [%message
          "The value's width differs from the source's"
            (name : string)
            ~source_width:(entry.width : int)
            ~value_width:(Bits.width value : int)]
    | Source _ ->
      let%map (_ : string) =
        System_console.eval
          t.console
          (sprintf
             "issp_write_source_data %s 0x%s"
             (System_console.brace claimed)
             (hex_of_bits value))
      in
      ()
  ;;
end
