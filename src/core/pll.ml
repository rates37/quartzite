open! Base
open Hardcaml

module Make (Device : sig
    val family : Family.t

    module Attribute : Attribute_intf.S
  end) : Pll_intf.S = struct
  let primitive = "altpll"

  (* The post-scale counters (c0 to c4) *)
  let max_outputs = 5

  (* The widest range across all speed grades in the datasheet. Some parts reject clocks
     near each end.

     TODO: narrow this per speed grade. (needs the speed grade on [Part.t]) *)
  let input_range_hz = 5_000_000, 472_500_000
  let intended_device_family = Family.to_string Device.family

  module Output = struct
    type t =
      { frequency_hz : int
      ; phase_degrees : float
      ; duty_cycle_percent : int
      }
    [@@deriving sexp_of, equal]

    let create ?(phase_degrees = 0.) ?(duty_cycle_percent = 50) ~frequency_hz () =
      { frequency_hz; phase_degrees; duty_cycle_percent }
    ;;
  end

  module Config = struct
    type solved =
      { output : Output.t
      ; post_scale : int
      }
    [@@deriving sexp_of]

    type t =
      { input : Clock.t
      ; multiply_by : int
      ; divide_by : int
      ; solved : solved list
      }
    [@@deriving sexp_of]

    let default_tolerance_ppm = 100
    let max_counter = 512

    (* From the MAX 10 Clocking and PLL User Guide and Cyclone IV Device Handbook. Both
       give the same ranges. *)
    let pfd_range_hz = 5_000_000, 325_000_000
    let vco_range_hz = 600_000_000, 1_300_000_000

    let ppm ~actual ~requested =
      (actual -. Int.to_float requested) /. Int.to_float requested *. 1e6
    ;;

    let post_scale_for ~vco_hz ~target_hz =
      let post_scale =
        Float.iround_nearest_exn (vco_hz /. Int.to_float target_hz)
        |> Int.max 1
        |> Int.min max_counter
      in
      let actual = vco_hz /. Int.to_float post_scale in
      post_scale, ppm ~actual ~requested:target_hz
    ;;

    (* Ranks by the worst output error then by the total error. The second key makes a tie
       independent of the order the loop tries VCO frequencies in. *)
    let compare_cost (worst, total) (worst', total') =
      match Float.compare worst worst' with
      | 0 -> Float.compare total total'
      | ordering -> ordering
    ;;

    let solve ~(input : Clock.t) ~targets =
      let reference = Int.to_float input.frequency_hz in
      let pfd_low, pfd_high = pfd_range_hz in
      let vco_low, vco_high = vco_range_hz in
      (* The PFD minimum limits [divide_by] to 10 for a 50 MHz reference, and the VCO range
         allows about 14 values of [multiply_by] for each. *)
      let best = ref None in
      for divide_by = 1 to max_counter do
        let pfd = reference /. Int.to_float divide_by in
        if
          Float.( >= ) pfd (Int.to_float pfd_low)
          && Float.( <= ) pfd (Int.to_float pfd_high)
        then (
          let multiply_low =
            Float.iround_up_exn (Int.to_float vco_low /. pfd) |> Int.max 1
          in
          let multiply_high =
            Float.iround_down_exn (Int.to_float vco_high /. pfd) |> Int.min max_counter
          in
          for multiply_by = multiply_low to multiply_high do
            let vco_hz = pfd *. Int.to_float multiply_by in
            let solved =
              List.map targets ~f:(fun target_hz -> post_scale_for ~vco_hz ~target_hz)
            in
            let errors = List.map solved ~f:(fun (_, error) -> Float.abs error) in
            let cost =
              ( Option.value_exn (List.max_elt errors ~compare:Float.compare)
              , List.fold errors ~init:0. ~f:( +. ) )
            in
            match !best with
            | Some (previous, _, _, _) when compare_cost previous cost <= 0 -> ()
            | _ ->
              best
              := Some (cost, multiply_by, divide_by, List.map solved ~f:(fun (c, _) -> c))
          done)
      done;
      !best
    ;;

    let vco_hz t =
      Int.to_float t.input.Clock.frequency_hz
      *. Int.to_float t.multiply_by
      /. Int.to_float t.divide_by
    ;;

    let actual_frequencies_hz t =
      List.map t.solved ~f:(fun solved -> vco_hz t /. Int.to_float solved.post_scale)
    ;;

    let check_output (output : Output.t) =
      if output.frequency_hz <= 0
      then
        Or_error.error_s
          [%message
            "A PLL output frequency must be positive"
              ~requested:(output.frequency_hz : int)]
      else if output.duty_cycle_percent < 1 || output.duty_cycle_percent > 99
      then
        Or_error.error_s
          [%message
            "A PLL duty cycle is a percentage between 1 and 99"
              ~requested:(output.duty_cycle_percent : int)]
      else Ok ()
    ;;

    let create ?(tolerance_ppm = default_tolerance_ppm) ~input ~outputs () =
      let low, high = input_range_hz in
      let input_frequency_hz = input.Clock.frequency_hz in
      if List.is_empty outputs
      then
        Or_error.error_s
          [%message "A PLL needs at least one output clock" ~(input : Clock.t)]
      else if List.length outputs > max_outputs
      then
        Or_error.error_s
          [%message
            "This PLL has fewer output clocks than were asked for"
              ~primitive
              ~requested:(List.length outputs : int)
              ~(max_outputs : int)]
      else if input_frequency_hz < low || input_frequency_hz > high
      then
        Or_error.error_s
          [%message
            "This PLL will not lock to that input frequency"
              ~primitive
              ~(input : Clock.t)
              ~lowest_hz:(low : int)
              ~highest_hz:(high : int)]
      else
        let open Or_error.Let_syntax in
        let%bind () = List.map outputs ~f:check_output |> Or_error.all_unit in
        let targets = List.map outputs ~f:(fun output -> output.Output.frequency_hz) in
        match solve ~input ~targets with
        | None ->
          Or_error.error_s
            [%message
              "No PLL counters reach these frequencies from this reference"
                ~reference_hz:(input.frequency_hz : int)
                ~requested_hz:(targets : int list)
                ~(vco_range_hz : int * int)
                ~(pfd_range_hz : int * int)
                ~hint:"the VCO cannot run at a frequency that divides to all of these"]
        | Some (_, multiply_by, divide_by, post_scales) ->
          let t =
            { input
            ; multiply_by
            ; divide_by
            ; solved =
                List.map2_exn outputs post_scales ~f:(fun output post_scale ->
                  { output; post_scale })
            }
          in
          let missed =
            List.zip_exn (actual_frequencies_hz t) outputs
            |> List.filter_map ~f:(fun (actual, (output : Output.t)) ->
              let error = ppm ~actual ~requested:output.frequency_hz in
              if Float.( > ) (Float.abs error) (Int.to_float tolerance_ppm)
              then Some (output.frequency_hz, actual, error)
              else None)
          in
          if List.is_empty missed
          then Ok t
          else (
            let missed =
              List.map missed ~f:(fun (requested_hz, closest_hz, error_ppm) ->
                [%message
                  "" ~(requested_hz : int) ~(closest_hz : float) ~(error_ppm : float)])
            in
            Or_error.error_s
              [%message
                "No PLL counters reach these frequencies within the tolerance"
                  ~reference_hz:(input.frequency_hz : int)
                  ~closest:(missed : Sexp.t list)
                  ~(tolerance_ppm : int)
                  ~hint:"raise [tolerance_ppm], or ask for a frequency the VCO divides to"])
    ;;

    let input t = t.input
    let outputs t = List.map t.solved ~f:(fun solved -> solved.output)
    let multiply_by t = t.multiply_by
    let divide_by t = t.divide_by
    let post_scale_counters t = List.map t.solved ~f:(fun solved -> solved.post_scale)
    let rec gcd a b = if b = 0 then a else gcd b (a % b)

    let factors t =
      List.map t.solved ~f:(fun solved ->
        let divide_by = t.divide_by * solved.post_scale in
        let common = gcd t.multiply_by divide_by in
        t.multiply_by / common, divide_by / common)
    ;;

    let error_ppm t =
      List.map2_exn (actual_frequencies_hz t) t.solved ~f:(fun actual solved ->
        ppm ~actual ~requested:solved.output.frequency_hz)
    ;;

    let output_clocks t =
      List.mapi (actual_frequencies_hz t) ~f:(fun index frequency ->
        let name = Printf.sprintf "pll_clk%d" index in
        { Clock.name; port = name; frequency_hz = Float.iround_nearest_exn frequency })
    ;;

    let period_ps frequency_hz = Float.iround_nearest_exn (1e12 /. frequency_hz)

    let phase_shift_ps t solved =
      let period = 1e12 /. (vco_hz t /. Int.to_float solved.post_scale) in
      Float.iround_nearest_exn (solved.output.Output.phase_degrees /. 360. *. period)
    ;;

    (* The input frequency is period in picoseconds. The phase shift is in picoseconds as
       a string, in the format the IP catalogue writes.

       TODO: Only tested the phase shift and the duty cycle of 0 and 50 in compiled designs.
       Compile an output shifted by 90 degrees and read the phase in the Clocks panel of
       the .sta.rpt. *)
    let parameters t =
      let string name value = Parameter.create ~name ~value:(String value) in
      let int name value = Parameter.create ~name ~value:(Int value) in
      let outputs_used = List.length t.solved in
      List.concat
        [ [ string "intended_device_family" intended_device_family
          ; string "lpm_type" primitive
          ; string "operation_mode" "NORMAL"
          ; string "pll_type" "AUTO"
          ; string "bandwidth_type" "AUTO"
          ; string "compensate_clock" "CLK0"
          ; string "self_reset_on_loss_lock" "OFF"
          ; int
              "inclk0_input_frequency"
              (period_ps (Int.to_float t.input.Clock.frequency_hz))
          ; int "width_clock" max_outputs
          ; string "port_inclk0" "PORT_USED"
          ; string "port_inclk1" "PORT_UNUSED"
          ; string "port_areset" "PORT_USED"
          ; string "port_locked" "PORT_USED"
          ]
          (* [clk] is one vector, so every bit counts as connected. Marking the unused
           outputs PORT_UNUSED frees their counters. *)
        ; List.init max_outputs ~f:(fun index ->
            string
              (Printf.sprintf "port_clk%d" index)
              (if index < outputs_used then "PORT_USED" else "PORT_UNUSED"))
        ; List.concat_mapi
            (List.zip_exn t.solved (factors t))
            ~f:(fun index (solved, (multiply_by, divide_by)) ->
              [ int (Printf.sprintf "clk%d_multiply_by" index) multiply_by
              ; int (Printf.sprintf "clk%d_divide_by" index) divide_by
              ; int
                  (Printf.sprintf "clk%d_duty_cycle" index)
                  solved.output.Output.duty_cycle_percent
              ; string
                  (Printf.sprintf "clk%d_phase_shift" index)
                  (Int.to_string (phase_shift_ps t solved))
              ])
        ]
    ;;
  end

  type t =
    { clocks : Signal.t list
    ; locked : Signal.t
    ; domains : Domain.t list
    }

  let domains config ~clocks ~locked =
    List.map2_exn clocks (Config.output_clocks config) ~f:(fun clock spec ->
      Reset.synchronize (module Device.Attribute) ~clock ~spec ~locked)
  ;;

  module Sim = struct
    let lock_cycles = 8

    let create config ~clock ~areset =
      let open Signal in
      let spec = Reg_spec.create () ~clock ~clear:areset in
      let count =
        reg_fb
          spec
          ~enable:vdd
          ~width:(Int.ceil_log2 (lock_cycles + 1))
          ~f:(fun count -> mux2 (count ==:. lock_cycles) count (count +:. 1))
      in
      let clocks = List.map (Config.outputs config) ~f:(fun _ -> clock) in
      let locked = count ==:. lock_cycles in
      { clocks; locked; domains = domains config ~clocks ~locked }
    ;;
  end

  let create ?instance scope config ~clock ~areset =
    Build_inputs.contribute (Build_inputs.sdc [ Sdc.Derive_pll_clocks ]);
    if Scope.flatten_design scope
    then Sim.create config ~clock ~areset
    else (
      (* The second [inclk] bit selects a second reference clock. Library doesn't
         switch references, so it's tied low here. *)
      let inclk = Signal.concat_msb [ Signal.gnd; clock ] in
      let instantiation =
        Instantiation.create
          ()
          ?instance
          ~name:primitive
          ~parameters:(Config.parameters config)
          ~inputs:[ "inclk", inclk; "areset", areset ]
          ~outputs:[ "clk", max_outputs; "locked", 1 ]
      in
      let clk = Map.find_exn instantiation "clk" in
      let clocks =
        List.mapi (Config.outputs config) ~f:(fun index _ -> Signal.bit clk index)
      in
      let locked = Map.find_exn instantiation "locked" in
      { clocks; locked; domains = domains config ~clocks ~locked })
  ;;
end
