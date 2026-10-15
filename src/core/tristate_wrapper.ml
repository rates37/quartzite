open! Base

module Port = struct
  type t =
    { pad : string
    ; width : int
    ; input : string
    ; output : string
    ; output_enable : string
    }
  [@@deriving sexp_of, equal]
end

let check ~inputs ~outputs (port : Port.t) =
  let expect ~direction ~ports name =
    match List.Assoc.find ports name ~equal:String.equal with
    | Some width when width = port.width -> ()
    | found ->
      raise_s
        [%message
          "A tristate port names a top-level port that is missing or of another width"
            ~pad:port.pad
            ~(direction : string)
            ~port:(name : string)
            ~expected_width:(port.width : int)
            ~found_width:(found : int option)]
  in
  expect ~direction:"input" ~ports:inputs port.input;
  expect ~direction:"output" ~ports:outputs port.output;
  expect ~direction:"output" ~ports:outputs port.output_enable
;;

type direction =
  | Input
  | Output
  | Inout
[@@deriving sexp_of, equal]

(* One bit of a pin-facing port. [direction] is [None] for a bit left off. *)
type bit =
  { index : int
  ; pin : string
  ; direction : direction option
  }

type group =
  | Plain_input of
      { port : string
      ; bits : bit list
      }
  | Plain_output of
      { port : string
      ; bits : bit list
      }
  | Pad of
      { tristate : Port.t
      ; bits : bit list
      }

type t =
  { name : string
  ; core : string
  ; groups : group list
  }

let pin_name ~pins ~port ~width index =
  let matches (pin : Pin.t) =
    String.equal pin.port port
    &&
    match pin.index with
    | Some pin_index -> pin_index = index
    | None -> index = 0
  in
  match List.find pins ~f:matches with
  | Some pin -> Pin.name pin
  | None -> if width = 1 then port else Printf.sprintf "%s[%d]" port index
;;

let create ~name ~core ~inputs ~outputs ~tristates ~pins ~read ~output_enable =
  List.iter tristates ~f:(check ~inputs ~outputs);
  let bits ~port ~width ~direction =
    List.init width ~f:(fun index ->
      { index; pin = pin_name ~pins ~port ~width index; direction = direction index })
  in
  let tristate_of_input input =
    List.find tristates ~f:(fun (tristate : Port.t) -> String.equal tristate.input input)
  in
  let is_tristate_output output =
    List.exists tristates ~f:(fun (tristate : Port.t) ->
      String.equal tristate.output output || String.equal tristate.output_enable output)
  in
  let input_groups =
    List.map inputs ~f:(fun (port, width) ->
      match tristate_of_input port with
      | Some tristate ->
        let direction index =
          let is_read = read tristate.input index in
          match output_enable tristate.output_enable index with
          | Some false -> Option.some_if is_read Input
          | Some true -> Some (if is_read then Inout else Output)
          | None -> Some Inout
        in
        Pad { tristate; bits = bits ~port:tristate.pad ~width ~direction }
      | None ->
        Plain_input
          { port
          ; bits =
              bits ~port ~width ~direction:(fun index ->
                Option.some_if (read port index) Input)
          })
  in
  let output_groups =
    List.filter_map outputs ~f:(fun (port, width) ->
      Option.some_if
        (not (is_tristate_output port))
        (Plain_output { port; bits = bits ~port ~width ~direction:(fun _ -> Some Output) }))
  in
  { name; core; groups = input_groups @ output_groups }
;;

let group_bits = function
  | Plain_input { bits; _ } | Plain_output { bits; _ } | Pad { bits; _ } -> bits
;;

let group_name = function
  | Plain_input { port; _ } | Plain_output { port; _ } -> port
  | Pad { tristate; _ } -> tristate.pad
;;

(* The direction every bit shares where none is left off. Such a group is declared as one
   port. *)
let whole group =
  match group_bits group with
  | [] -> None
  | first :: rest ->
    (match first.direction with
     | None -> None
     | Some direction ->
       Option.some_if
         (List.for_all rest ~f:(fun bit ->
            Option.equal equal_direction bit.direction (Some direction)))
         direction)
;;

let pins t =
  List.concat_map t.groups ~f:(fun group ->
    List.filter_map (group_bits group) ~f:(fun bit ->
      Option.map bit.direction ~f:(fun direction -> bit.pin, direction)))
;;

let pins_left_off t =
  List.concat_map t.groups ~f:(fun group ->
    List.filter_map (group_bits group) ~f:(fun bit ->
      Option.some_if (Option.is_none bit.direction) bit.pin))
;;

let ports t =
  List.concat_map t.groups ~f:(fun group ->
    match whole group with
    | Some _ -> [ group_name group, List.length (group_bits group) ]
    | None ->
      List.filter_map (group_bits group) ~f:(fun bit ->
        Option.map bit.direction ~f:(fun _ -> bit.pin, 1)))
;;

let range width = if width = 1 then "" else Printf.sprintf "[%d:0] " (width - 1)

(* A Verilog escaped identifier ends at the first space, which is part of the name's
   syntax. *)
let escaped pin = Printf.sprintf "\\%s " pin

let direction_keyword = function
  | Input -> "input"
  | Output -> "output"
  | Inout -> "inout"
;;

let declarations group =
  match whole group with
  | Some direction ->
    let width = List.length (group_bits group) in
    [ Printf.sprintf
        "    %s %s%s"
        (direction_keyword direction)
        (range width)
        (group_name group)
    ]
  | None ->
    List.filter_map (group_bits group) ~f:(fun bit ->
      Option.map bit.direction ~f:(fun direction ->
        Printf.sprintf "    %s %s" (direction_keyword direction) (escaped bit.pin)))
;;

(* The wrapper-side name of one kept bit. *)
let reference group bit =
  match whole group with
  | Some _ ->
    if List.length (group_bits group) = 1
    then group_name group
    else Printf.sprintf "%s[%d]" (group_name group) bit.index
  | None -> escaped bit.pin
;;

(* What the core's input port reads: the pins that are read, and 0 where a pin is left
   off or only driven. *)
let input_connection group ~is_read =
  let bits = group_bits group in
  let width = List.length bits in
  match whole group with
  | Some (Input | Inout) -> group_name group
  | Some Output | None ->
    if not (List.exists bits ~f:is_read)
    then Printf.sprintf "%d'b0" width
    else
      List.rev bits
      |> List.map ~f:(fun bit -> if is_read bit then reference group bit else "1'b0")
      |> String.concat ~sep:", "
      |> Printf.sprintf "{%s}"
;;

let is_read_direction bit =
  match bit.direction with
  | Some (Input | Inout) -> true
  | Some Output | None -> false
;;

let connections group =
  let connect port value = Printf.sprintf "      .%s(%s)" port value in
  match group with
  | Plain_input { port; _ } ->
    [ connect port (input_connection group ~is_read:is_read_direction) ]
  | Plain_output { port; _ } -> [ connect port port ]
  | Pad { tristate; _ } ->
    [ connect tristate.input (input_connection group ~is_read:is_read_direction) ]
;;

let pad_outputs_connections = function
  | Pad { tristate; _ } ->
    [ Printf.sprintf "      .%s(%s)" tristate.output tristate.output
    ; Printf.sprintf "      .%s(%s)" tristate.output_enable tristate.output_enable
    ]
  | Plain_input _ | Plain_output _ -> []
;;

let wires = function
  | Pad { tristate; _ } ->
    [ Printf.sprintf "  wire %s%s;" (range tristate.width) tristate.output
    ; Printf.sprintf "  wire %s%s;" (range tristate.width) tristate.output_enable
    ]
  | Plain_input _ | Plain_output _ -> []
;;

let buffers group =
  match group with
  | Plain_input _ | Plain_output _ -> []
  | Pad { tristate; bits } ->
    let width = List.length bits in
    (match whole group with
     | Some Input -> []
     | Some Output -> [ Printf.sprintf "  assign %s = %s;" tristate.pad tristate.output ]
     | Some Inout when width = 1 ->
       [ Printf.sprintf
           "  assign %s = %s ? %s : 1'bz;"
           tristate.pad
           tristate.output_enable
           tristate.output
       ]
     | Some Inout ->
       let index = tristate.pad ^ "_bit" in
       [ Printf.sprintf "  genvar %s;" index
       ; "  generate"
       ; Printf.sprintf
           "    for (%s = 0; %s < %d; %s = %s + 1) begin : %s_buffer"
           index
           index
           width
           index
           index
           tristate.pad
       ; Printf.sprintf
           "      assign %s[%s] = %s[%s] ? %s[%s] : 1'bz;"
           tristate.pad
           index
           tristate.output_enable
           index
           tristate.output
           index
       ; "    end"
       ; "  endgenerate"
       ]
     | None ->
       let bit_of name index =
         if width = 1 then name else Printf.sprintf "%s[%d]" name index
       in
       List.filter_map bits ~f:(fun bit ->
         match bit.direction with
         | None | Some Input -> None
         | Some Output ->
           Some
             (Printf.sprintf
                "  assign %s= %s;"
                (escaped bit.pin)
                (bit_of tristate.output bit.index))
         | Some Inout ->
           Some
             (Printf.sprintf
                "  assign %s= %s ? %s : 1'bz;"
                (escaped bit.pin)
                (bit_of tristate.output_enable bit.index)
                (bit_of tristate.output bit.index))))
;;

let verilog t =
  let declarations = List.concat_map t.groups ~f:declarations in
  let connections =
    List.concat_map t.groups ~f:connections
    @ List.concat_map t.groups ~f:pad_outputs_connections
  in
  String.concat
    ~sep:"\n"
    (List.concat
       [ [ Printf.sprintf
             "// Generated by quartzite. Connects the pins a design uses to %s,"
             t.core
         ; "// and joins its input, output, and output-enable ports into bidirectional \
            pins."
         ; "// Do not edit; regenerate instead."
         ; Printf.sprintf "module %s (" t.name
         ; String.concat ~sep:",\n" declarations
         ; ");"
         ; ""
         ]
       ; List.concat_map t.groups ~f:wires
       ; [ ""; Printf.sprintf "  %s core (" t.core; String.concat ~sep:",\n" connections ]
       ; [ "  );"; "" ]
       ; List.concat_map t.groups ~f:buffers
       ; [ "endmodule"; "" ]
       ])
;;
