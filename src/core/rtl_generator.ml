(* rtl_generator.ml *)
open! Base
open Hardcaml

module Make (B : Board_intf.S) = struct
  module User_application = User_application.Make (B)

  (* The name of the generated module, which is also what the .qsf has to give as
     TOP_LEVEL_ENTITY. *)
  let top_name =
    String.map (String.lowercase B.name) ~f:(fun c ->
      if Char.is_alphanum c then c else '_')
    ^ "_top"
  ;;

  let num_clocks = List.length B.clocks
  let display_bits = if B.seven_segment_decimal_point then 8 else 7

  module Top = struct
    (* The port names come from the board ("sw" on a DE board, and one entry per clock
       out of [Clock.port]), so they can't be written as [@rtlname] literals here. The
       ppx gives us the shape of the record, then [Interface.Update] swaps in the board's
       names. The two [Pre_*] modules exist only for that. *)
    module Pre_i = struct
      type 'a t =
        { clocks : 'a list [@length num_clocks]
        ; switches : 'a [@bits B.num_switches]
        ; keys : 'a [@bits B.num_keys]
        ; peripherals : 'a B.Peripherals.I.t
        }
      [@@deriving sexp_of, hardcaml]
    end

    module Pre_o = struct
      type 'a t =
        { leds : 'a [@bits B.num_leds]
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
              ; switches = B.switches_port, B.num_switches
              ; keys = B.keys_port, B.num_keys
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
              { Pre_o.leds = B.leds_port, B.num_leds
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

  (* The primary clock is a board oscillator, so the saturating counter in [Reset] is the
     right reset for it. A domain clocked by a PLL output is not, and takes
     [Reset.synchronize] instead. *)
  (* Exposed so [Board_sim.release_reset] doesn't have to repeat the number. *)
  let power_on_reset_cycles = Reset.power_on_cycles

  let create user_create scope (i : Signal.t Top.I.t) =
    let open Signal in
    (* [Top.I.clocks] is in the order the board lists them, so a clock is found by
       position. [Board.Make] has already checked that every one of these lookups
       succeeds. *)
    let clock_port (clock : Clock.t) =
      match List.findi B.clocks ~f:(fun _ candidate -> Clock.equal candidate clock) with
      | Some (index, _) -> List.nth_exn i.clocks index
      | None ->
        raise_s
          [%message
            "Board asks for a clock it does not declare"
              ~board:(B.name : string)
              ~(clock : Clock.t)
              ~clocks:(B.clocks : Clock.t list)]
    in
    let clock = clock_port B.primary_clock in
    let other_clocks = B.Clocks.map B.Clocks.clocks ~f:clock_port in
    let clear = Reset.power_on ~clock in
    (* Polarity is a board property. This is the only place it gets applied. *)
    let buttons = if B.keys_active_low then ~:(i.keys) else i.keys in
    let output =
      user_create
        scope
        { User_application.I.clock
        ; clear
        ; other_clocks
        ; switches = i.switches
        ; buttons
        ; peripherals = i.peripherals
        }
    in
    (* The decimal point is the top bit of the physical port where the board wires one,
       and the whole lot gets inverted for a common-anode display. [Seven_segment.to_char]
       decodes this layout, which is how the tests check the inversion. *)
    let pack_display (display : Signal.t Seven_segment.t) =
      let packed =
        if B.seven_segment_decimal_point
        then concat_msb [ display.dp; display.segments ]
        else display.segments
      in
      if B.seven_segment_active_low then ~:packed else packed
    in
    let { User_application.O.leds; seven_segment; peripherals } = output in
    (* Without this the mismatch surfaces from deep inside Hardcaml as "length mismatch in
       map2_exn: 7 <> 6", which says nothing about displays. *)
    if List.length seven_segment <> B.num_seven_segment
    then
      raise_s
        [%message
          "A design must return one glyph per display"
            ~returned:(List.length seven_segment : int)
            ~expected:(B.num_seven_segment : int)
            ~hint:"start from [empty_output], or pad with [Seven_segment.none]"];
    { Top.O.leds; seven_segment = List.map seven_segment ~f:pack_display; peripherals }
  ;;

  (* Elaboration produces the build inputs: a driver contributes as it builds
     signals, so the .qip a design needs is known only once the design has been run. *)
  let circuit user_create =
    let module Circuit = Circuit.With_interface (Top.I) (Top.O) in
    let scope = Scope.create ~flatten_design:false () in
    let circuit, build_inputs =
      Build_inputs.collect (fun () ->
        Circuit.create_exn ~name:top_name (create user_create scope))
    in
    circuit, scope, build_inputs
  ;;

  let generate user_create output_mode =
    let circuit, scope, build_inputs = circuit user_create in
    Rtl.output ~output_mode ~database:(Scope.circuit_database scope) Verilog circuit;
    build_inputs
  ;;
end
