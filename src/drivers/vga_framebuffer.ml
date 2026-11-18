open! Base
open Hardcaml
open Quartzite

module Write = struct
  type 'a t =
    { address : 'a
    ; data : 'a
    ; enable : 'a
    }
  [@@deriving sexp_of]
end

let bits ~width ~height ~bpp = width * height * bpp

module Status = struct
  type 'a t =
    { video : 'a
    ; frame_tick : Signal.t
    ; in_vertical_blank : Signal.t
    }
end

module type S = sig
  type rgb
  type video

  module Status = Status

  val create
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> video Or_error.t

  val create_with_status
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> video Status.t Or_error.t

  val layer
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> rgb Vga_layer.t Or_error.t

  val layer_with_status
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> rgb Vga_layer.t Status.t Or_error.t
end

(* The base-2 log of [visible / size], if that ratio is a power of two. *)
let scale_shift ~visible ~size =
  if size > 0 && visible % size = 0 && Int.is_pow2 (visible / size)
  then Some (Int.ceil_log2 (visible / size))
  else None
;;

module Make (Video : sig
    module Rgb : Interface.S

    type video

    val create
      :  ?latency:int
      -> Vga_pixel_clock.t
      -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
      -> video
  end) =
struct
  module Status = Status

  let layer_with_status
        device
        pixel_clock
        ~write_clock
        ~width
        ~height
        ~bpp
        ~palette
        ~(write : Signal.t Write.t)
    =
    let open Or_error.Let_syntax in
    let module Device = (val device : Device_intf.S) in
    let module Memory = Memory.Make (Device) in
    let timing = Vga_pixel_clock.timing pixel_clock in
    let domain = Vga_pixel_clock.domain pixel_clock in
    let depth = width * height in
    let%bind () = Memory.check_fits ~width:bpp ~depth in
    let%bind () =
      if Array.length palette = 1 lsl bpp
      then Ok ()
      else
        Or_error.error_s
          [%message
            "A framebuffer's palette has one colour per pixel value"
              (bpp : int)
              ~expected:(1 lsl bpp : int)
              ~colours:(Array.length palette : int)]
    in
    let%bind () =
      let widths = Signal.(width write.address, width write.data, width write.enable) in
      let expected = Signal.address_bits_for depth, bpp, 1 in
      if [%equal: int * int * int] widths expected
      then Ok ()
      else (
        let address, data, enable = widths in
        let expected_address, expected_data, expected_enable = expected in
        Or_error.error_s
          [%message
            "A framebuffer write has the wrong widths"
              (address : int)
              (data : int)
              (enable : int)
              (expected_address : int)
              (expected_data : int)
              (expected_enable : int)])
    in
    let%map x_shift, y_shift =
      match
        ( scale_shift ~visible:timing.h_visible ~size:width
        , scale_shift ~visible:timing.v_visible ~size:height )
      with
      | Some x, Some y -> Ok (x, y)
      | _ ->
        Or_error.error_s
          [%message
            "A framebuffer scales to the visible area by a power of two in each direction"
              (width : int)
              (height : int)
              ~visible:((timing.h_visible, timing.v_visible) : int * int)]
    in
    let columns = width in
    let rows = height in
    let open Signal in
    let address_bits = address_bits_for depth in
    let spec = Domain.reg_spec domain in
    (* Cycle 0: the address under the raster, registered.
       Cycle 1: the memory reads it.
       Cycle 2: the pixel value through the palette. *)
    let pixel ~x ~y =
      let column = drop_bottom x x_shift in
      let row = drop_bottom y y_shift in
      (* Past the framebuffer's edge, in the blanking, the address would run beyond the
         memory, so it reads address 0 instead. *)
      let inside = column <:. columns &: (row <:. rows) in
      let address =
        reg
          spec
          (mux2
             inside
             (uresize
                (uresize row address_bits *: of_int ~width:address_bits columns)
                address_bits
              +: uresize column address_bits)
             (zero address_bits))
      in
      let value =
        Memory.simple_dual_port
          ~name:"framebuffer"
          ~clock:write_clock
          ~read_clock:domain.clock
          ~write_enable:write.enable
          ~write_address:write.address
          ~write_data:write.data
          ~read_address:address
          ~depth
          ()
      in
      Video.Rgb.Of_signal.mux value (Array.to_list palette)
    in
    (* The layer's memory is built now, from wires for the raster's position, so its
       block RAM is in place however the layer is used. *)
    let raster_y = ref None in
    let layer =
      Vga_layer.build timing ~latency:2 ~f:(fun ~x ~y ->
        raster_y := Some y;
        { Vga_layer.colour = pixel ~x ~y; opaque = vdd })
    in
    let y = Option.value_exn !raster_y in
    (* The blanking level changes twice per frame and holds for whole lines, so a
       two-register synchroniser takes it across without a missed change. *)
    let blank_on_pixel_clock = reg spec (y >=:. timing.v_visible) in
    let in_vertical_blank =
      Utilities.synchronizer
        (module Device.Attribute)
        ~clock:write_clock
        blank_on_pixel_clock
    in
    let previous = reg (Reg_spec.create ~clock:write_clock ()) in_vertical_blank in
    { Status.video = layer
    ; frame_tick = in_vertical_blank &: ~:previous
    ; in_vertical_blank
    }
  ;;

  let layer device pixel_clock ~write_clock ~width ~height ~bpp ~palette ~write =
    layer_with_status device pixel_clock ~write_clock ~width ~height ~bpp ~palette ~write
    |> Or_error.map ~f:(fun (status : _ Status.t) -> status.video)
  ;;

  let to_video pixel_clock (layer : _ Vga_layer.t) =
    Video.create ~latency:layer.latency pixel_clock ~pixel:(fun ~x ~y ->
      (layer.pixel ~x ~y).colour)
  ;;

  let create_with_status
        device
        pixel_clock
        ~write_clock
        ~width
        ~height
        ~bpp
        ~palette
        ~write
    =
    layer_with_status device pixel_clock ~write_clock ~width ~height ~bpp ~palette ~write
    |> Or_error.map ~f:(fun (status : _ Status.t) ->
      { status with video = to_video pixel_clock status.video })
  ;;

  let create device pixel_clock ~write_clock ~width ~height ~bpp ~palette ~write =
    layer device pixel_clock ~write_clock ~width ~height ~bpp ~palette ~write
    |> Or_error.map ~f:(to_video pixel_clock)
  ;;
end
