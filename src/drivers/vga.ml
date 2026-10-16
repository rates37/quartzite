open! Base
open Hardcaml
open Quartzite
module Timing = Vga_timing

module Pixel_clock = struct
  type t =
    { domain : Domain.t
    ; timing : Timing.t
    ; sdc_names : (string * string) option
    }

  let create (module Pll : Pll_intf.S) ?(instance = "vga_pll") scope timing ~reference =
    let config =
      match Timing.pll_config (module Pll) ~input:reference.Domain.spec timing with
      | Ok config -> config
      | Error error ->
        raise_s
          [%message
            "The PLL cannot make this video mode's pixel clock"
              ~pixel_clock_hz:(timing.pixel_clock_hz : float)
              ~reference:(reference.spec : Clock.t)
              (error : Error.t)]
    in
    let pll =
      Pll.create ~instance scope config ~clock:reference.clock ~areset:reference.clear
    in
    (* derive_pll_clocks names a clock after the PLL output pin whose path starts with
       the instances above this one. The leading [*] matches them. *)
    let output = Printf.sprintf "*%s|auto_generated|pll1|clk[0]" instance in
    Build_inputs.contribute
      (Build_inputs.sdc
         [ Sdc.Asynchronous_clock_groups [ [ reference.spec.name ]; [ output ] ] ]);
    { domain = List.hd_exn pll.domains; timing; sdc_names = Some (output, output) }
  ;;

  let of_domain domain timing = { domain; timing; sdc_names = None }
  let domain t = t.domain
  let timing t = t.timing
  let sdc_clock t = Option.map t.sdc_names ~f:fst
  let sdc_pll_output t = Option.map t.sdc_names ~f:snd
end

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
  let x_bits = num_bits_to_represent (h_total - 1) in
  let y_bits = num_bits_to_represent (v_total - 1) in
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
  let in_h_sync = x >=:. h_sync_start &: (x <:. h_sync_start + timing.h_sync) in
  (* The vertical pulse starts and ends where a horizontal one starts. *)
  let v_sync_end = v_sync_start + timing.v_sync in
  let in_v_sync =
    y
    ==:. v_sync_start
    &: (x >=:. h_sync_start)
    |: (y >:. v_sync_start &: (y <:. v_sync_end))
    |: (y ==:. v_sync_end &: (x <:. h_sync_start))
  in
  let level ~positive pulse = if positive then pulse else ~:pulse in
  let start_of_line = x ==:. 0 in
  { Raster.x
  ; y
  ; active = x <:. timing.h_visible &: (y <:. timing.v_visible)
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
end

module Resistor_ladder = struct
  module O = Interface.Empty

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

  (* Every port has one pin per bit and every pin is on a port. *)
  let () =
    let ports = O.to_list O.port_names_and_widths in
    List.iter ports ~f:(fun (port, width) ->
      let pins =
        List.count Config.pins ~f:(fun (pin : Pin.t) -> String.equal pin.port port)
      in
      if pins <> width
      then
        raise_s
          [%message
            "The VGA pins do not match the ports"
              (port : string)
              (width : int)
              (pins : int)]);
    List.iter Config.pins ~f:(fun (pin : Pin.t) ->
      if not (List.Assoc.mem ports pin.port ~equal:String.equal)
      then raise_s [%message "A VGA pin is on no port" (pin : Pin.t)])
  ;;

  let pin_groups = [ "vga", Config.pins ]
  let sdc_constraints = []
  let tristate_ports = []
  let off = O.map O.port_widths ~f:Signal.zero

  let video_ports =
    List.filter Config.pins ~f:(fun (pin : Pin.t) ->
      List.mem
        [ "vga_r"; "vga_g"; "vga_b"; "vga_hs"; "vga_vs" ]
        pin.port
        ~equal:String.equal)
    |> Pin.port_patterns
  ;;

  let create pixel_clock ~pixel =
    let open Signal in
    let domain = Pixel_clock.domain pixel_clock in
    let timing = Pixel_clock.timing pixel_clock in
    let raster = raster ~clock:domain.clock ~clear:domain.clear timing in
    let colour = pixel ~x:raster.x ~y:raster.y in
    Rgb.iter2 colour Rgb.port_widths ~f:(fun signal expected ->
      if width signal <> expected
      then
        raise_s
          [%message
            "A VGA pixel colour has the wrong width"
              ~colour:(Rgb.map colour ~f:width : int Rgb.t)
              ~expected:(Rgb.port_widths : int Rgb.t)]);
    let spec = Domain.reg_spec domain in
    (* A sync pin clears to its idle level so a monitor sees no pulse while the pixel
       clock is in reset. *)
    let sync ~positive level =
      reg (Reg_spec.override spec ~clear_to:(if positive then gnd else vdd)) level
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

  module Sim = struct
    type t =
      { timing : Timing.t
      ; mutable last_hs : bool
      ; mutable last_vs : bool
      ; mutable pixel : int
        (** Cycles since the last horizontal sync pulse started, or [None] before the
          first one. *)
      ; mutable line : int option
        (** Horizontal sync pulses since the vertical one started, counting from 0, or
          [None] while no frame is being captured. *)
      ; frame : int array
      ; mutable captured : int
      ; frames : int array Queue.t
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
      }
    ;;

    (* A channel scaled from its own width to 8 bits. *)
    let to_8_bits bits =
      let max = (1 lsl Bits.width bits) - 1 in
      ((Bits.to_int bits * 255) + (max / 2)) / max
    ;;

    let model t (o : Bits.t ref O.t) =
      let timing = t.timing in
      let hs = Bool.equal (Bits.to_bool !(o.hs)) timing.h_sync_positive in
      let vs = Bool.equal (Bits.to_bool !(o.vs)) timing.v_sync_positive in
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
