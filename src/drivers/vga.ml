open! Base
open Hardcaml
open Quartzite
module Timing = Vga_timing
module Pixel_clock = Vga_pixel_clock
module Layer = Vga_layer

let get_clocks pattern = Printf.sprintf "[get_clocks {%s}]" pattern

module Raster = struct
  type 'a t =
    { x : 'a
    ; y : 'a
    ; active : 'a
    ; hs : 'a
    ; vs : 'a
    ; start_of_frame : 'a
    ; start_of_line : 'a
    }
  [@@deriving sexp_of, hardcaml]
end

let raster ~clock ~clear (timing : Timing.t) =
  let open Signal in
  let h_total = Timing.h_total timing in
  let v_total = Timing.v_total timing in
  let h_sync_start = timing.h_visible + timing.h_front in
  let v_sync_start = timing.v_visible + timing.v_front in
  let x_bits = Timing.x_bits timing in
  let y_bits = Timing.y_bits timing in
  let spec = Reg_spec.create ~clock ~clear () in
  let x = wire x_bits in
  let y = wire y_bits in
  let end_of_line = x ==:. h_total - 1 in
  x
  <== reg
        (Reg_spec.override spec ~clear_to:(of_int ~width:x_bits h_sync_start))
        (mux2 end_of_line (zero x_bits) (x +:. 1));
  y
  <== reg
        (Reg_spec.override spec ~clear_to:(of_int ~width:y_bits v_sync_start))
        ~enable:end_of_line
        (mux2 (y ==:. v_total - 1) (zero y_bits) (y +:. 1));
  let in_h_sync =
    reduce ~f:( &: ) [ x >=:. h_sync_start; x <:. h_sync_start + timing.h_sync ]
  in
  (* The vertical pulse starts and ends where a horizontal one starts. *)
  let v_sync_end = v_sync_start + timing.v_sync in
  let in_v_sync =
    let from_first_pulse =
      reduce ~f:( &: ) [ y ==:. v_sync_start; x >=:. h_sync_start ]
    in
    let lines_between = reduce ~f:( &: ) [ y >:. v_sync_start; y <:. v_sync_end ] in
    let to_last_pulse = reduce ~f:( &: ) [ y ==:. v_sync_end; x <:. h_sync_start ] in
    reduce ~f:( |: ) [ from_first_pulse; lines_between; to_last_pulse ]
  in
  let level ~positive pulse = if positive then pulse else ~:pulse in
  let start_of_line = x ==:. 0 in
  { Raster.x
  ; y
  ; active = reduce ~f:( &: ) [ x <:. timing.h_visible; y <:. timing.v_visible ]
  ; hs = level ~positive:timing.h_sync_positive in_h_sync
  ; vs = level ~positive:timing.v_sync_positive in_v_sync
  ; start_of_frame = start_of_line &: (y ==:. 0)
  ; start_of_line
  }
;;

module type Dac = sig
  module O : Interface.S

  val drive : pixel_clock:Signal.t -> active:Signal.t -> Signal.t O.t
  val sdc_constraints : Pixel_clock.t -> video_ports:string list -> Sdc.t list
  val message_policy : Message_policy.t
end

module Resistor_ladder = struct
  module O = Interface.Empty

  let message_policy = Message_policy.empty
  let drive ~pixel_clock:_ ~active:_ = Interface.Empty.None

  let sdc_constraints pixel_clock ~video_ports =
    match Pixel_clock.sdc_clock pixel_clock with
    | None -> []
    | Some clock ->
      let period_ns = 1e9 /. (Pixel_clock.timing pixel_clock).pixel_clock_hz in
      [ Sdc.Output_delay
          { clock = get_clocks clock
          ; min_ns = 0.
          ; max_ns = period_ns /. 2.
          ; ports = video_ports
          ; add_delay = false
          }
      ]
  ;;
end

module Adv7123 = struct
  module O = struct
    type 'a t =
      { clk : 'a [@rtlname "vga_clk"]
      ; blank_n : 'a [@rtlname "vga_blank_n"]
      ; sync_n : 'a [@rtlname "vga_sync_n"]
      }
    [@@deriving sexp_of, hardcaml]
  end

  let sdc_clock = "vga_dac_clock"

  let message_policy =
    Message_policy.create
      [ Message_policy.allow
          15064
          ~because:
            "the DAC's clock pin is the inverted pixel clock, which leaves the PLL \
             through ordinary routing. The DAC samples half a pixel after the data \
             changes, and the timing report shows the margin with that routing included"
      ]
  ;;

  let drive ~pixel_clock ~active =
    { O.clk = Signal.( ~: ) pixel_clock; blank_n = active; sync_n = Signal.gnd }
  ;;

  (* ADV7123 datasheet rev. D, 3.3 V timing specifications: data and control setup
     t1 = 0.2 ns, hold t2 = 1.5 ns, both to the rising edge of CLOCK. The 5 V table has a
     longer setup of 0.5 ns. *)
  let setup_ns = 0.2
  let hold_ns = 1.5

  let sdc_constraints pixel_clock ~video_ports =
    match Pixel_clock.sdc_pll_output pixel_clock with
    | None -> []
    | Some pll_output ->
      [ Sdc.Create_generated_clock
          { name = sdc_clock
          ; source = Raw (Printf.sprintf "[get_pins -compatibility_mode {%s}]" pll_output)
          ; target = Ports [ "vga_clk" ]
          ; multiply_by = None
          ; divide_by = None
          ; phase_degrees = None
          ; invert = true
          }
      ; Sdc.Output_delay
          { clock = sdc_clock
          ; min_ns = -.hold_ns
          ; max_ns = setup_ns
          ; ports = video_ports @ [ "vga_blank_n"; "vga_sync_n" ]
          ; add_delay = false
          }
      ]
  ;;
end

module Make (Config : sig
    val red_bits : int
    val green_bits : int
    val blue_bits : int

    module Dac : Dac

    val pins : Pin.t list
  end) =
struct
  let () =
    List.iter
      [ "red_bits", Config.red_bits
      ; "green_bits", Config.green_bits
      ; "blue_bits", Config.blue_bits
      ]
      ~f:(fun (name, bits) ->
        if bits < 1 || bits > 8
        then
          raise_s
            [%message "A VGA colour channel has 1 to 8 bits" (name : string) (bits : int)])
  ;;

  module Rgb = struct
    type 'a t =
      { r : 'a [@bits Config.red_bits]
      ; g : 'a [@bits Config.green_bits]
      ; b : 'a [@bits Config.blue_bits]
      }
    [@@deriving sexp_of, hardcaml]
  end

  module Dac_pins = Config.Dac.O

  module O = struct
    type 'a t =
      { r : 'a [@bits Config.red_bits] [@rtlname "vga_r"]
      ; g : 'a [@bits Config.green_bits] [@rtlname "vga_g"]
      ; b : 'a [@bits Config.blue_bits] [@rtlname "vga_b"]
      ; hs : 'a [@rtlname "vga_hs"]
      ; vs : 'a [@rtlname "vga_vs"]
      ; dac : 'a Config.Dac.O.t
      }
    [@@deriving sexp_of, hardcaml]
  end

  let pin_groups = [ "vga", Config.pins ]
  let sdc_constraints = []
  let tristate_ports = []

  let () =
    Pin_check.check
      ~driver:"VGA"
      ~ports:
        (Pin_check.pads
           ~ports:(O.to_list O.port_names_and_widths)
           ~tristates:tristate_ports)
      ~pins:Config.pins
  ;;

  let off = O.map O.port_widths ~f:Signal.zero

  let video_ports =
    List.filter Config.pins ~f:(fun (pin : Pin.t) ->
      List.mem
        [ "vga_r"; "vga_g"; "vga_b"; "vga_hs"; "vga_vs" ]
        pin.port
        ~equal:String.equal)
    |> Pin.port_patterns
  ;;

  let check_colour =
    let module Widths = Width_check.Make (Rgb) in
    Widths.check ~what:"A VGA pixel colour"
  ;;

  let create ?(latency = 0) pixel_clock ~pixel =
    let open Signal in
    let domain = Pixel_clock.domain pixel_clock in
    let timing = Pixel_clock.timing pixel_clock in
    let raster = raster ~clock:domain.clock ~clear:domain.clear timing in
    let colour = pixel ~x:raster.x ~y:raster.y in
    check_colour colour;
    let spec = Domain.reg_spec domain in
    if latency < 0
    then raise_s [%message "A VGA pixel latency is 0 or more" (latency : int)];
    (* A sync pin and every register before it clear to the pin's idle level, so it carries
       no pulse while the pixel clock is in reset, and none in the cycles after, while the
       registers below still hold their clear values. *)
    let idle ~positive = if positive then gnd else vdd in
    (* The raster's other outputs are delayed by [latency] cycles to line up with the colour
       from [pixel]. *)
    let delay ?clear_to signal =
      if latency = 0
      then signal
      else (
        let spec =
          Option.value_map clear_to ~default:spec ~f:(fun clear_to ->
            Reg_spec.override spec ~clear_to)
        in
        pipeline spec ~n:latency signal)
    in
    let raster =
      { (Raster.map raster ~f:delay) with
        hs = delay ~clear_to:(idle ~positive:timing.h_sync_positive) raster.hs
      ; vs = delay ~clear_to:(idle ~positive:timing.v_sync_positive) raster.vs
      }
    in
    let sync ~positive level =
      reg (Reg_spec.override spec ~clear_to:(idle ~positive)) level
    in
    let blank channel = mux2 raster.active channel (zero (width channel)) in
    let active = reg spec raster.active in
    Build_inputs.contribute
      (Build_inputs.sdc (Config.Dac.sdc_constraints pixel_clock ~video_ports));
    { O.r = reg spec (blank colour.r)
    ; g = reg spec (blank colour.g)
    ; b = reg spec (blank colour.b)
    ; hs = sync ~positive:timing.h_sync_positive raster.hs
    ; vs = sync ~positive:timing.v_sync_positive raster.vs
    ; dac = Config.Dac.drive ~pixel_clock:domain.clock ~active
    }
  ;;

  let of_layer pixel_clock (layer : Signal.t Rgb.t Layer.t) =
    create ~latency:layer.latency pixel_clock ~pixel:(fun ~x ~y ->
      (layer.pixel ~x ~y).colour)
  ;;

  let compose pixel_clock (layers : Signal.t Rgb.t Layer.t list) =
    if List.is_empty layers
    then raise_s [%message "[Vga.compose] takes at least one layer"];
    let latency =
      List.fold layers ~init:0 ~f:(fun latency (layer : _ Layer.t) ->
        Int.max latency layer.latency)
    in
    let spec = Domain.reg_spec (Pixel_clock.domain pixel_clock) in
    let pixel ~x ~y =
      (* Each layer's pixel is delayed to arrive with the slowest layer's. The delay
         comes after the layer so a layer's own use of [x] and [y] is delayed with it. *)
      let pixels =
        List.map layers ~f:(fun (layer : _ Layer.t) ->
          let (pixel : _ Layer.pixel) = layer.pixel ~x ~y in
          let n = latency - layer.latency in
          let delay signal = if n = 0 then signal else Signal.pipeline spec ~n signal in
          { Layer.colour = Rgb.map pixel.colour ~f:delay; opaque = delay pixel.opaque })
      in
      List.reduce_exn (List.rev pixels) ~f:(fun below (above : _ Layer.pixel) ->
        { Layer.colour = Rgb.Of_signal.mux2 above.opaque above.colour below.colour
        ; opaque = Signal.(above.opaque |: below.opaque)
        })
    in
    { Layer.pixel; latency }
  ;;

  let of_rgb24 colour =
    let channel ~shift ~bits =
      Signal.of_int ~width:bits (((colour lsr shift) land 0xff) lsr (8 - bits))
    in
    { Rgb.r = channel ~shift:16 ~bits:Config.red_bits
    ; g = channel ~shift:8 ~bits:Config.green_bits
    ; b = channel ~shift:0 ~bits:Config.blue_bits
    }
  ;;

  let of_rgb24_signal colour =
    if Signal.width colour <> 24
    then
      raise_s
        [%message
          "[of_rgb24_signal] takes a 24-bit colour" ~width:(Signal.width colour : int)];
    let channel ~shift ~bits = Signal.select colour (shift + 7) (shift + 8 - bits) in
    { Rgb.r = channel ~shift:16 ~bits:Config.red_bits
    ; g = channel ~shift:8 ~bits:Config.green_bits
    ; b = channel ~shift:0 ~bits:Config.blue_bits
    }
  ;;

  module Video = struct
    module Rgb = Rgb

    type video = Signal.t O.t

    let create = create
    let of_rgb24 = of_rgb24
  end

  module Text_mode = Vga_text_mode.Make (Video)
  module Framebuffer = Vga_framebuffer.Make (Video)

  module Sim = struct
    type t =
      { timing : Timing.t
      ; mutable last_hs : bool
      ; mutable last_vs : bool
      ; mutable pixel : int (** Cycles since the last horizontal sync pulse started. *)
      ; mutable line : int option
        (** Horizontal sync pulses since the vertical one started, counting from 0, or
          [None] while no frame is being captured. *)
      ; frame : int array
      ; mutable captured : int
      ; frames : int array Queue.t
      ; mutable cycle : int
      ; mutable h_start : int option
        (** The cycle the last horizontal pulse started, or [None] before the first. *)
      ; mutable hsyncs : int (** Horizontal pulses started so far. *)
      ; mutable v_start : int option
        (** [hsyncs] when the last vertical pulse started, or [None] before the first. *)
      }

    let monitor (timing : Timing.t) =
      { timing
      ; last_hs = false
      ; last_vs = false
      ; pixel = 0
      ; line = None
      ; frame = Array.create ~len:(timing.h_visible * timing.v_visible) 0
      ; captured = 0
      ; frames = Queue.create ()
      ; cycle = 0
      ; h_start = None
      ; hsyncs = 0
      ; v_start = None
      }
    ;;

    (* A channel scaled from its own width to 8 bits. *)
    let to_8_bits bits =
      let max = (1 lsl Bits.width bits) - 1 in
      ((Bits.to_int bits * 255) + (max / 2)) / max
    ;;

    (* Checks each pulse's period and width against the mode, horizontal ones in cycles and
       vertical ones in horizontal pulses. A measurement needs the start of the pulse it
       counts from. A pin active on the first sample is a pulse already under way, e.g., a
       sync register at its power-up value of 0 before its clear sets the idle level, so
       it starts no measurement. *)
    let check_sync t ~hs ~vs =
      let timing = t.timing in
      let first = t.cycle = 0 in
      let check what ~measured ~expected =
        if measured <> expected
        then
          raise_s
            [%message
              "The VGA sync timing differs from the mode"
                (what : string)
                (measured : int)
                (expected : int)
                ~cycle:(t.cycle : int)]
      in
      if hs && (not t.last_hs) && not first
      then (
        Option.iter t.h_start ~f:(fun start ->
          check
            "cycles between horizontal pulses"
            ~measured:(t.cycle - start)
            ~expected:(Timing.h_total timing));
        t.h_start <- Some t.cycle;
        t.hsyncs <- t.hsyncs + 1);
      if t.last_hs && not hs
      then
        Option.iter t.h_start ~f:(fun start ->
          check
            "cycles in a horizontal pulse"
            ~measured:(t.cycle - start)
            ~expected:timing.h_sync);
      (* A vertical pulse starts and ends where a horizontal one starts, so [hsyncs] already
         counts the pulse starting on this cycle. *)
      if vs && (not t.last_vs) && not first
      then (
        Option.iter t.v_start ~f:(fun start ->
          check
            "lines between vertical pulses"
            ~measured:(t.hsyncs - start)
            ~expected:(Timing.v_total timing));
        t.v_start <- Some t.hsyncs);
      if t.last_vs && not vs
      then
        Option.iter t.v_start ~f:(fun start ->
          check
            "lines in a vertical pulse"
            ~measured:(t.hsyncs - start)
            ~expected:timing.v_sync)
    ;;

    let model t (o : Bits.t ref O.t) =
      let timing = t.timing in
      let hs = Bool.equal (Bits.to_bool !(o.hs)) timing.h_sync_positive in
      let vs = Bool.equal (Bits.to_bool !(o.vs)) timing.v_sync_positive in
      check_sync t ~hs ~vs;
      t.cycle <- t.cycle + 1;
      if vs && not t.last_vs
      then (
        (* The line counter steps to 0 at the next horizontal pulse, which in a VESA mode
           starts on this same cycle. *)
        t.line <- Some (-1);
        t.captured <- 0);
      if hs && not t.last_hs
      then (
        t.pixel <- 0;
        t.line <- Option.map t.line ~f:(fun line -> line + 1))
      else t.pixel <- t.pixel + 1;
      t.last_hs <- hs;
      t.last_vs <- vs;
      Option.iter t.line ~f:(fun line ->
        let column = t.pixel - (timing.h_sync + timing.h_back) in
        (* A line's visible pixels come after the back porch that follows the horizontal
           pulse of the line before. So line [v_sync + v_back], counting the line the
           vertical pulse starts on as 0, shows its pixels after pulse
           [v_sync + v_back - 1]. *)
        let row = line + 1 - (timing.v_sync + timing.v_back) in
        if column >= 0 && column < timing.h_visible && row >= 0 && row < timing.v_visible
        then (
          t.frame.((row * timing.h_visible) + column)
          <- (to_8_bits !(o.r) lsl 16) lor (to_8_bits !(o.g) lsl 8) lor to_8_bits !(o.b);
          t.captured <- t.captured + 1;
          if t.captured = Array.length t.frame
          then (
            Queue.enqueue t.frames (Array.copy t.frame);
            t.line <- None;
            t.captured <- 0)))
    ;;

    let num_frames t = Queue.length t.frames

    let ppm t n =
      let frame = Queue.get t.frames n in
      let header =
        Printf.sprintf "P6\n%d %d\n255\n" t.timing.h_visible t.timing.v_visible
      in
      let body =
        String.init
          (3 * Array.length frame)
          ~f:(fun i ->
            Char.of_int_exn ((frame.(i / 3) lsr (8 * (2 - (i % 3)))) land 0xff))
      in
      header ^ body
    ;;

    let write_ppm t ~dir =
      if not (Stdlib.Sys.file_exists dir) then Stdlib.Sys.mkdir dir 0o755;
      for n = 0 to num_frames t - 1 do
        Stdio.Out_channel.write_all
          (Printf.sprintf "%s/frame_%04d.ppm" dir n)
          ~data:(ppm t n)
      done
    ;;
  end
end
