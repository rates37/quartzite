(* pll_intf.ml *)
open! Base
open Hardcaml

(** A phase-locked loop, used to derive other clocks from a board oscillator.

    The primitive and the way its parameters are encoded differ by family: altpll on MAX
    10 and Cyclone IV, altera_pll on Cyclone V. A design asks for output frequencies in
    hertz and the device works out how to get there, so nothing about the megafunction's
    parameter names reaches a design.

    Two things a design has to do with what it gets back. Hold the derived domain in reset
    until [locked] is high, with [Reset.synchronize]. The output clock is not trustworthy
    before that. And check [Config.actual_frequencies_hz] against what was asked for,
    since a PLL reaches a ratio of integers and not an arbitrary frequency. *)

module type S = sig
  (** The megafunction to instantiate in the generated RTL. *)
  val primitive : string

  (** The most output clocks this primitive can produce. *)
  val max_outputs : int

  (** Input frequencies the PLL will lock to. Bounds are inclusive. *)
  val input_range_hz : int * int

  (** One requested output clock. *)
  module Output : sig
    type t =
      { frequency_hz : int
      ; phase_degrees : float
      ; duty_cycle_percent : int
      }
    [@@deriving sexp_of, equal]

    (** Defaults: [phase_degrees = 0.], [duty_cycle_percent = 50]. *)
    val create
      :  ?phase_degrees:float
      -> ?duty_cycle_percent:int
      -> frequency_hz:int
      -> unit
      -> t
  end

  (** A solved PLL: the requested outputs, the required counter settings, and the
      frequencies those settings produce. Solving can fail, so [create] below takes
      a [Config.t] and always succeeds.

      One voltage-controlled oscillator feeds every output. It runs at
      [input * multiply_by / divide_by], and each output is that divided again by its own
      post-scale counter. *)
  module Config : sig
    type t [@@deriving sexp_of]

    (** Used when [create] is not given a [tolerance_ppm]. *)
    val default_tolerance_ppm : int

    (** Frequency range of the phase-frequency detector, which is the reference over
        [divide_by]. Inclusive, and the reason [divide_by] is small: a 50 MHz reference
        cannot be divided by more than ten before the detector is out of range. *)
    val pfd_range_hz : int * int

    (** Frequency range of the VCO. Inclusive. Every output is this divided by an integer,
        which is what makes some frequencies unreachable however close the arithmetic
        gets. *)
    val vco_range_hz : int * int

    (** Solves for the counters that get from [input] to every output at once.

        Returns an error: if [outputs] is empty or longer than [max_outputs], if [input]'s
        frequency is outside [input_range_hz], if a duty cycle is not between 1 and 99, or
        if the best counters for an output miss its frequency by more than [tolerance_ppm].

        The megafunction is given a ratio, and solves for them again itself. Solving here
        against the same limits ensures that the two agree: given a ratio no legal counter
        reaches and it silently builds a different frequency. *)
    val create
      :  ?tolerance_ppm:int
      -> input:Clock.t
      -> outputs:Output.t list
      -> unit
      -> t Or_error.t

    val input : t -> Clock.t
    val outputs : t -> Output.t list

    (** The VCO's multiplier and divider shared by every output. *)
    val multiply_by : t -> int

    val divide_by : t -> int

    (** What the VCO runs at. *)
    val vco_hz : t -> float

    (** The post-scale counter of each output in the order asked for. *)
    val post_scale_counters : t -> int list

    (** Multiply and divide factor per output in lowest terms, which is the form the
        megafunction's parameters take. *)
    val factors : t -> (int * int) list

    (** What each output runs at: the VCO over its post-scale counter. A design deriving
        timing from a PLL output wants this rather than the frequency it asked for. *)
    val actual_frequencies_hz : t -> float list

    (** Signed error of each output against what was requested in parts per million. *)
    val error_ppm : t -> float list

    (** Each output as a [Clock.t] carrying the frequency rounded to whole hertz. For
        [Utilities.strobe_hz] and [Clock.cycles_of_span].

        The name is for reading. A derived clock is never a [Sdc.Create_clock]:
        [Sdc.Derive_pll_clocks] declares the outputs of every PLL in the design and names
        them after the instantiation path. *)
    val output_clocks : t -> Clock.t list

    (** The megafunction parameters this config comes to. Exposed so a test can read them
        without building a circuit. *)
    val parameters : t -> Parameter.t list
  end

  (** What you get back from instantiating a PLL. *)
  type t =
    { clocks : Signal.t list (** One clock per requested output in the order asked for. *)
    ; locked : Signal.t
      (** Goes high once the PLL has locked. Hold the derived domain in reset until then
              with [Reset.synchronize]. The output clocks aren't trustworthy before it. *)
    }

  (** Instantiates the family's PLL, and contributes [Sdc.Derive_pll_clocks] to the
      project so the derived domain is analysed. Without that the timing report says the
      design meets timing because it never looked at the domain.

      [areset] resets the PLL asynchronously and is active high. Tie it low if nothing
      resets it.

      When [scope] is flattening, [Sim.create] runs instead of the megafunction.
      Cyclesim has no model for a vendor primitive, and a design that instantiated one
      unconditionally could not be simulated at all. [Board_sim] creates a flattened
      scope, so a design gets the model in simulation and the megafunction in the
      generated RTL with no branch of its own. *)
  val create
    :  ?instance:string
    -> Scope.t
    -> Config.t
    -> clock:Signal.t
    -> areset:Signal.t
    -> t

  (** The simulation model, for a test that wants it without a flattened scope.

      Cyclesim has one clock, so every output is the reference clock itself: a design that
      divides a clock by two is simulated as though it did not. What the model does
      reproduce is [locked] arriving late, which is the part a design has logic for. *)
  module Sim : sig
    (** Cycles after [areset] falls before [locked] goes high. *)
    val lock_cycles : int

    val create : Config.t -> clock:Signal.t -> areset:Signal.t -> t
  end
end

(** The altpll implementation, shared by the families that use that megafunction, which is
    MAX 10 and Cyclone IV here. The family is a parameter because
    [intended_device_family] is the one thing in the parameter list that differs, and
    getting it from [Family.t] means the string in the .qsf and the string the
    megafunction is given cannot be different.

    A device library applies this once. Nothing outside one should: a PLL reached other
    than through [Device.Pll] is a PLL for whichever family the caller guessed. *)
module Make (Device : sig
    val family : Family.t
  end) : S = struct
  let primitive = "altpll"

  (* c0 to c4. The counters exist on the die; this is not a limit of the megafunction. *)
  let max_outputs = 5

  (* The datasheet gives this per speed grade. Below is the widest range across all
     of them, so it will accept a clock that some parts would actually reject.

     TODO: narrow this per speed grade. It needs the speed grade on [Part.t], which
     nothing else wants yet. *)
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

    (* One VCO feeds every output. It runs at [reference * m / n], and output [i] is that
       divided by a post-scale counter [c]. So the outputs are not independent: they share
       [m] and [n], and only [c] is theirs.

       The frequency reported here has to be the one the part will run at. *)
    let max_counter = 512

    (* MAX 10 Clocking and PLL User Guide, and the Cyclone IV Device Handbook, which give
       the same two ranges. [input_range_hz] above is the third.

       Confirmed on both families by a compile: 25.175 MHz from 50 MHz solves to 145/288,
       and the timing report's Clocks panel gives the same multiply and divide factors for
       the PLL Quartus built on a 10M50 and on an EP4CE115. *)
    let pfd_range_hz = 5_000_000, 325_000_000
    let vco_range_hz = 600_000_000, 1_300_000_000

    let ppm ~actual ~requested =
      (actual -. Int.to_float requested) /. Int.to_float requested *. 1e6
    ;;

    (* The best post-scale counter for one output off a given VCO and the error it
       leaves, in ppm. *)
    let post_scale_for ~vco_hz ~target_hz =
      let post_scale =
        Float.iround_nearest_exn (vco_hz /. Int.to_float target_hz)
        |> Int.max 1
        |> Int.min max_counter
      in
      let actual = vco_hz /. Int.to_float post_scale in
      post_scale, ppm ~actual ~requested:target_hz
    ;;

    (* Every VCO frequency the part can produce from this reference, tried against every
       output. The bounds keep this to a few hundred iterations: the phase-frequency
       detector's lower limit caps [n] at ten for a 50 MHz reference, and the VCO's range
       leaves about fourteen values of [m] per [n]. *)
    let solve ~(input : Clock.t) ~targets =
      let reference = Int.to_float input.frequency_hz in
      let pfd_low, pfd_high = pfd_range_hz in
      let vco_low, vco_high = vco_range_hz in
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
            (* Worst output first, since a config is only as good as the output that
               misses by most, then the total, so a tie does not depend on the order the
               VCO frequencies were tried in. *)
            let cost =
              ( Option.value_exn (List.max_elt errors ~compare:Float.compare)
              , List.fold errors ~init:0. ~f:( +. ) )
            in
            match !best with
            | Some (previous, _, _, _) when Poly.( <= ) previous cost -> ()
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

    (* What the megafunction is told: the ratio of the reference each output comes to,
       in lowest terms. It recovers the counters from that, and reaches the same
       frequency, because the ratio was solved against the same counter limits. *)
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

    (* The megafunction takes the reference as a period in picoseconds and the phase shift
       of an output in picoseconds as a string, which is what the IP catalogue writes.

       TODO: only [inclk0_input_frequency] has been through a compile. A phase shift and
       a duty cycle other than 50 are transcribed from the IP catalogue's own output and
       nothing has measured one. Settle them by compiling a design with a shifted output
       and reading the phase Quartus reports in the .sta.rpt clocks panel. *)
    let period_ps frequency_hz = Float.iround_nearest_exn (1e12 /. frequency_hz)

    let phase_shift_ps t solved =
      let period = 1e12 /. (vco_hz t /. Int.to_float solved.post_scale) in
      Float.iround_nearest_exn (solved.output.Output.phase_degrees /. 360. *. period)
    ;;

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
            (* Left to the megafunction, an unconnected port is inferred from the
               connection, and every bit of [clk] is connected because it is one vector.
               Saying which outputs are used stops the unused ones costing a counter. *)
          ; string "port_inclk0" "PORT_USED"
          ; string "port_inclk1" "PORT_UNUSED"
          ; string "port_areset" "PORT_USED"
          ; string "port_locked" "PORT_USED"
          ]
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
    }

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
      { clocks = List.map (Config.outputs config) ~f:(fun _ -> clock)
      ; locked = count ==:. lock_cycles
      }
    ;;
  end

  let create ?instance scope config ~clock ~areset =
    (* Contributed whether the PLL is being simulated or synthesised. A contribution made
       outside a collection goes nowhere, and a simulation has no project files. *)
    Build_inputs.contribute (Build_inputs.sdc [ Sdc.Derive_pll_clocks ]);
    if Scope.flatten_design scope
    then Sim.create config ~clock ~areset
    else (
      (* [inclk] is two bits, for a design that switches between two reference clocks.
         The second is tied off here; nothing in this library switches. *)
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
      { clocks =
          List.mapi (Config.outputs config) ~f:(fun index _ -> Signal.bit clk index)
      ; locked = Map.find_exn instantiation "locked"
      })
  ;;
end
