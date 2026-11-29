open! Base
open Hardcaml

module Make (B : Board_intf.S) = struct
  module User_application = User_application.Make (B)

  let top_name = B.sanitised_name ^ "_top"
  let num_clocks = List.length B.clocks
  let display_bits = if B.seven_segment_decimal_point then 8 else 7

  module Top = struct
    module Pre_i = struct
      type 'a t =
        { clocks : 'a list [@length num_clocks]
        ; switches : 'a B.Switches.t
        ; keys : 'a B.Keys.t
        ; peripherals : 'a B.Peripherals.I.t
        }
      [@@deriving sexp_of, hardcaml]
    end

    module Pre_o = struct
      type 'a t =
        { leds : 'a B.Leds.t
        ; seven_segment : 'a list [@length B.num_seven_segment] [@bits display_bits]
        ; peripherals : 'a B.Peripherals.O.t
        }
      [@@deriving sexp_of, hardcaml]
    end

    module I = struct
      include Pre_i

      include (
        Interface.Update
          (Pre_i)
          (struct
            let port_names_and_widths =
              { Pre_i.clocks = List.map B.clocks ~f:(fun clock -> clock.Clock.port, 1)
              ; switches = B.Switches.port_names_and_widths
              ; keys = B.Keys.port_names_and_widths
              ; peripherals = B.Peripherals.I.port_names_and_widths
              }
            ;;
          end) :
            Interface.S with type 'a t := 'a Pre_i.t)
    end

    module O = struct
      include Pre_o

      include (
        Interface.Update
          (Pre_o)
          (struct
            let port_names_and_widths =
              { Pre_o.leds = B.Leds.port_names_and_widths
              ; seven_segment =
                  List.init B.num_seven_segment ~f:(fun i ->
                    Printf.sprintf "%s%d" B.seven_segment_port i, display_bits)
              ; peripherals = B.Peripherals.O.port_names_and_widths
              }
            ;;
          end) :
            Interface.S with type 'a t := 'a Pre_o.t)
    end
  end

  let power_on_reset_cycles = Reset.power_on_cycles
  let wrapper_name = top_name ^ "_pads"
  let top_inputs = Top.I.(to_list port_names_and_widths)
  let top_outputs = Top.O.(to_list port_names_and_widths)

  let make_wrapper ?instances ?core_ports ~read ~output_enable () =
    Tristate_wrapper.create
      ?instances
      ?core_ports
      ~name:wrapper_name
      ~core:top_name
      ~inputs:top_inputs
      ~outputs:top_outputs
      ~tristates:B.Peripherals.tristate_ports
      ~pins:B.Pins.all
      ~read
      ~output_enable
      ()
  ;;

  let pin_ports =
    Tristate_wrapper.ports
      (make_wrapper ~read:(fun _ _ -> true) ~output_enable:(fun _ _ -> None) ())
  ;;

  let wrapper ?instances ?core_ports circuit scope =
    let constants =
      List.map B.Peripherals.tristate_ports ~f:(fun port ->
        ( port.output_enable
        , Port_usage.constant_bits (Port_usage.output_exn circuit port.output_enable) ))
    in
    let output_enable port bit =
      Option.bind (List.Assoc.find constants port ~equal:String.equal) ~f:(fun bits ->
        bits.(bit))
    in
    (* The value for a pin that never drives, and an output enable that is a constant,
       reach no real pin, so neither keeps an input in use. *)
    let ignore_output port bit =
      List.exists B.Peripherals.tristate_ports ~f:(fun tristate ->
        (String.equal port tristate.output
         && Option.equal
              Bool.equal
              (output_enable tristate.output_enable bit)
              (Some false))
        || (String.equal port tristate.output_enable
            && Option.is_some (output_enable tristate.output_enable bit)))
    in
    let reads =
      Port_usage.read_bits ~database:(Scope.circuit_database scope) ~ignore_output circuit
    in
    let read port bit =
      Option.value_map
        (List.Assoc.find reads port ~equal:String.equal)
        ~default:false
        ~f:(fun bits -> bits.(bit))
    in
    make_wrapper ?instances ?core_ports ~read ~output_enable ()
  ;;

  let wrapper_build_inputs wrapper =
    let file = wrapper_name ^ ".v" in
    Build_inputs.concat
      [ Build_inputs.generated_file
          ~name:file
          ~contents:(Tristate_wrapper.verilog wrapper)
      ; Build_inputs.verilog_file file
      ; Build_inputs.top_level_entity wrapper_name
      ; Build_inputs.leave_pins_off (Tristate_wrapper.pins_left_off wrapper)
      ]
  ;;

  (* Hardcaml only emits the logic that reaches an output port. An instance with no
     output in use, such as a probe, selects between two copies of the first output port.
     The port's value is unchanged and Quartus removes the mux, keeping the instance.
     ANDing with zero does not work as Hardcaml folds it away away before emitting HDL. *)
  let keep_instances (top : Signal.t Top.O.t) kept =
    let open Signal in
    match kept with
    | [] -> top
    | _ ->
      let select = reduce ~f:( |: ) kept in
      let first = ref true in
      Top.O.map top ~f:(fun port ->
        if !first
        then (
          first := false;
          mux2 select port port)
        else port)
  ;;

  let create user_create scope (i : Signal.t Top.I.t) =
    let open Signal in
    (* [i.clocks] is in the board's order -> clock is found by position. [Board.Make]
       checks that each lookup succeeds. *)
    let clock_port (clock : Clock.t) =
      match List.findi B.clocks ~f:(fun _ candidate -> Clock.equal candidate clock) with
      | Some (index, _) -> List.nth_exn i.clocks index
      | None ->
        raise_s
          [%message
            "Board uses a clock missing from its clocks list"
              ~board:(B.name : string)
              ~(clock : Clock.t)
              ~clocks:(B.clocks : Clock.t list)]
    in
    let clock = clock_port B.primary_clock in
    let other_clocks = B.Clocks.map B.Clocks.clocks ~f:clock_port in
    let clear = Reset.power_on ~clock in
    (* Key and display polarity are applied here!!! *)
    (* XOR with a constant mask, all ones on an active-low board, gives both polarities
       the same circuit graph. Hardcaml numbers unnamed signals while walking that graph,
       so the polarity changes only the mask's line in the Verilog. A plain [~:] on one
       board and none on the other renumbers every later signal. Done for reliable testing
       purposes.*)
    let buttons =
      B.Keys.map i.keys ~f:(fun key ->
        let mask = if B.keys_active_low then ones (width key) else zero (width key) in
        key ^: mask)
    in
    let output, kept =
      Probe.collect (fun () ->
        user_create
          scope
          { User_application.I.clock
          ; clear
          ; other_clocks
          ; switches = i.switches
          ; buttons
          ; peripherals = i.peripherals
          })
    in
    let pack_display (display : Signal.t Seven_segment.t) =
      let packed =
        if B.seven_segment_decimal_point
        then concat_msb [ display.dp; display.segments ]
        else display.segments
      in
      if B.seven_segment_active_low then ~:packed else packed
    in
    let { User_application.O.leds; seven_segment; peripherals } = output in
    (* Without this check the mismatch raises inside Hardcaml as something like "length
       mismatch in map2_exn: 7 <> 6", which isn't sufficiently informative. *)
    if List.length seven_segment <> B.num_seven_segment
    then
      raise_s
        [%message
          "A design must return one glyph per display"
            ~returned:(List.length seven_segment : int)
            ~expected:(B.num_seven_segment : int)
            ~hint:"start from [empty_output], or pad with [Seven_segment.none]"];
    let top =
      { Top.O.leds; seven_segment = List.map seven_segment ~f:pack_display; peripherals }
    in
    keep_instances top kept
  ;;

  (* Every port of the core is either the board's, at the board's width, or one the design
     declared with [Core_port], at its declared width. Hardcaml's own port check rejects the
     declared ports, so it is relaxed and this check replaces it. *)
  let check_ports circuit (declared : Core_port.declared list) =
    let check ~(direction : [ `Input | `Output ]) ~board ports =
      List.iter ports ~f:(fun port ->
        let name = Port_usage.port_name port in
        let width = Signal.width port in
        let expected =
          match List.Assoc.find board name ~equal:String.equal with
          | Some width -> Some width
          | None ->
            List.find_map declared ~f:(fun (d : Core_port.declared) ->
              Option.some_if
                (String.equal d.name name
                 &&
                 match direction with
                 | `Output -> Option.is_some d.output
                 | `Input -> Option.is_none d.output)
                d.width)
        in
        match expected with
        | Some expected when expected = width -> ()
        | Some expected ->
          raise_s
            [%message
              "A top-level port has the wrong width"
                ~port:(name : string)
                (direction : [ `Input | `Output ])
                (width : int)
                (expected : int)]
        | None ->
          raise_s
            [%message
              "The design made a top-level port that is neither the board's nor declared"
                ~port:(name : string)
                (direction : [ `Input | `Output ])
                ~hint:
                  "a port beside the board's is declared with [Core_port.output] or \
                   [Core_port.input]"])
    in
    check ~direction:`Input ~board:top_inputs (Circuit.inputs circuit);
    check ~direction:`Output ~board:top_outputs (Circuit.outputs circuit)
  ;;

  module Memory = Memory.Make (B.Device)

  let circuit user_create =
    let module Circuit = Circuit.With_interface (Top.I) (Top.O) in
    let scope = Scope.create ~flatten_design:false () in
    let declared = ref [] in
    let config =
      { Hardcaml.Circuit.Config.default with
        port_checks = Relaxed
      ; modify_outputs =
          (fun outputs ->
            outputs
            @ List.filter_map !declared ~f:(fun (port : Core_port.declared) ->
              Option.map port.output ~f:(fun signal -> Signal.output port.name signal)))
      }
    in
    let circuit, build_inputs =
      Build_inputs.collect (fun () ->
        Circuit.create_exn ~config ~name:top_name (fun i ->
          let top, ports = Core_port.collect (fun () -> create user_create scope i) in
          declared := ports;
          top))
    in
    check_ports circuit !declared;
    Or_error.ok_exn (Memory.check_design_fits build_inputs);
    let core_ports =
      List.map !declared ~f:(fun (port : Core_port.declared) -> port.name, port.width)
    in
    let build_inputs =
      match Build_inputs.top_level_entity_override build_inputs with
      | None ->
        Build_inputs.combine
          build_inputs
          (wrapper_build_inputs
             (wrapper
                ~instances:(Build_inputs.wrapper_instances build_inputs)
                ~core_ports
                circuit
                scope))
      | Some entity ->
        if not (List.is_empty B.Peripherals.tristate_ports)
        then
          raise_s
            [%message
              "A design names its own top-level entity on a board with bidirectional pins"
                ~board:(B.name : string)
                (entity : string)
                ~hint:
                  "only the generated wrapper gives those pins an inout port, so it has \
                   to be the top level; drop the design's \
                   [Build_inputs.top_level_entity]"];
        build_inputs
    in
    circuit, scope, build_inputs
  ;;

  let generate user_create output_mode =
    let circuit, scope, build_inputs = circuit user_create in
    Rtl.output ~output_mode ~database:(Scope.circuit_database scope) Verilog circuit;
    build_inputs
  ;;

  let utilization user_create =
    let circuit, scope, _ = circuit user_create in
    Circuit_utilization.create ~database:(Scope.circuit_database scope) circuit
  ;;
end
