open! Base
open Hardcaml
open Quartzite

let cell_width = 8
let cell_height = Font_8x16.glyph_height
let max_columns = 128
let columns (timing : Vga_timing.t) = timing.h_visible / cell_width
let rows (timing : Vga_timing.t) = timing.v_visible / cell_height
let buffer_rows timing = 1 lsl Int.ceil_log2 (rows timing + 1)
let column_bits = Int.ceil_log2 max_columns

module Write = struct
  type 'a t =
    { row : 'a
    ; column : 'a [@bits column_bits]
    ; character : 'a [@bits 8]
    ; enable : 'a
    }
  [@@deriving sexp_of, hardcaml]
end

module type S = sig
  type rgb
  type video

  val create
    :  ?foreground:int
    -> ?background:int
    -> (module Device_intf.S)
    -> Scope.t
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> write:Signal.t Write.t
    -> scroll:Signal.t
    -> video

  val layer
    :  ?foreground:int
    -> ?background:int
    -> (module Device_intf.S)
    -> Scope.t
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> write:Signal.t Write.t
    -> scroll:Signal.t
    -> rgb Vga_layer.t
end

(* The font as ROM contents: glyph [code], row [row] at address [code * 16 + row]. *)
let font_contents =
  Array.concat_map Font_8x16.glyphs ~f:(fun glyph ->
    Array.init cell_height ~f:(fun row -> Bits.of_int ~width:8 (Char.to_int glyph.[row])))
;;

let gray_of_binary binary = Signal.(binary ^: srl binary 1)

let binary_of_gray gray =
  (* Bit n of the binary is the XOR of bits n and up of the Gray code. *)
  let width = Signal.width gray in
  List.init width ~f:(fun bit ->
    Signal.select gray (width - 1) bit
    |> Signal.bits_lsb
    |> Signal.reduce ~f:Signal.( ^: ))
  |> List.rev
  |> Signal.concat_msb
;;

module Make (Video : sig
    module Rgb : Interface.S

    type video

    val create
      :  ?latency:int
      -> Vga_pixel_clock.t
      -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
      -> video

    val of_rgb24 : int -> Signal.t Rgb.t
  end) =
struct
  let layer
        ?(foreground = 0xffffff)
        ?(background = 0x000000)
        device
        scope
        pixel_clock
        ~write_clock
        ~(write : Signal.t Write.t)
        ~scroll
    =
    let open Signal in
    let module Device = (val device : Device_intf.S) in
    let module Memory = Memory.Make (Device) in
    let timing = Vga_pixel_clock.timing pixel_clock in
    let domain = Vga_pixel_clock.domain pixel_clock in
    if
      timing.h_visible % cell_width <> 0
      || timing.v_visible % cell_height <> 0
      || columns timing > max_columns
    then
      raise_s
        [%message
          "Text mode needs a visible area of whole 8x16 cells, at most 128 columns wide"
            ~h_visible:(timing.h_visible : int)
            ~v_visible:(timing.v_visible : int)];
    let row_bits = Int.ceil_log2 (buffer_rows timing) in
    if width scroll <> row_bits || width write.row <> row_bits
    then
      raise_s
        [%message
          "Text mode's [scroll] and [write.row] are each one bit per buffer row bit"
            ~expected:(row_bits : int)
            ~scroll:(width scroll : int)
            ~row:(width write.row : int)];
    (* [scroll] as a Gray code, registered on the write clock, then synchronized onto the
       pixel clock bit by bit. One bit of a Gray code changes per step, so at most one bit
       is mid-change, and either value of it gives a step of [scroll]. *)
    let scroll =
      reg (Reg_spec.create () ~clock:write_clock) (gray_of_binary scroll)
      |> bits_lsb
      |> List.map
           ~f:(Utilities.synchronizer (module Device.Attribute) ~clock:domain.clock)
      |> concat_lsb
      |> binary_of_gray
    in
    let buffer ~read_address =
      Memory.simple_dual_port
        ~name:"text_buffer"
        ~clock:write_clock
        ~read_clock:domain.clock
        ~write_enable:write.enable
        ~write_address:(write.row @: write.column)
        ~write_data:write.character
        ~read_address
        ~depth:(buffer_rows timing * max_columns)
        ()
    in
    let spec = Domain.reg_spec domain in
    let foreground = Video.of_rgb24 foreground in
    let background = Video.of_rgb24 background in
    (* Cycle 0: the cell under the raster.
       Cycle 1: its character, and the glyph row.
       Cycle 2: the row of pixels, and the pixel. *)
    Vga_layer.build timing ~latency:2 ~f:(fun ~x ~y ->
      let screen_row = drop_bottom y (Int.ceil_log2 cell_height) in
      let buffer_row =
        uresize (screen_row +: uresize scroll (width screen_row)) row_bits
      in
      let column = uresize (drop_bottom x (Int.ceil_log2 cell_width)) column_bits in
      let character = buffer ~read_address:(buffer_row @: column) in
      let glyph_row = reg spec (sel_bottom y (Int.ceil_log2 cell_height)) in
      let pixels =
        Memory.rom
          ~name:"font_8x16"
          scope
          ~contents:font_contents
          ~clock:domain.clock
          ~address:(sel_bottom character 7 @: glyph_row)
      in
      (* Codes of 128 and above have no glyph. *)
      let ascii = reg spec ~:(msb character) in
      let column_in_cell = pipeline spec ~n:2 (sel_bottom x (Int.ceil_log2 cell_width)) in
      (* The leftmost pixel is the most significant bit. *)
      let lit = ascii &: mux column_in_cell (bits_msb pixels) in
      { Vga_layer.colour = Video.Rgb.Of_signal.mux2 lit foreground background
      ; opaque = lit
      })
  ;;

  let create ?foreground ?background device scope pixel_clock ~write_clock ~write ~scroll =
    let layer =
      layer ?foreground ?background device scope pixel_clock ~write_clock ~write ~scroll
    in
    Video.create ~latency:layer.latency pixel_clock ~pixel:(fun ~x ~y ->
      (layer.pixel ~x ~y).colour)
  ;;
end

module Console = struct
  type t =
    { write : Signal.t Write.t
    ; scroll : Signal.t
    ; ready : Signal.t
    }

  let fifo_depth = 64

  let create (domain : Domain.t) timing ~(byte : Signal.t With_valid.t) =
    let open Signal in
    let spec = Domain.reg_spec domain in
    let columns = columns timing in
    let rows = rows timing in
    let row_bits = Int.ceil_log2 (buffer_rows timing) in
    let take_byte = wire 1 in
    let fifo =
      Fifo.create
        ~ram_attributes:[]
        ~showahead:true
        ~capacity:fifo_depth
        ~clock:domain.clock
        ~clear:domain.clear
        ~wr:byte.valid
        ~d:byte.value
        ~rd:take_byte
        ()
    in
    let column = Always.Variable.reg spec ~width:column_bits in
    let row = Always.Variable.reg spec ~width:row_bits in
    let scroll = Always.Variable.reg spec ~width:row_bits in
    let clearing = Always.Variable.reg spec ~width:1 in
    let clear_column = Always.Variable.reg spec ~width:column_bits in
    let after_carriage_return = Always.Variable.reg spec ~width:1 in
    let write_enable = Always.Variable.wire ~default:gnd in
    let write_column = Always.Variable.wire ~default:(zero column_bits) in
    let write_character = Always.Variable.wire ~default:(zero 8) in
    let take = Always.Variable.wire ~default:gnd in
    let buffer_row screen_row = uresize (screen_row +: scroll.value) row_bits in
    let character = fifo.q in
    let is code = character ==:. Char.to_int code in
    let new_line =
      Always.
        [ column <--. 0
        ; clearing <-- vdd
        ; clear_column <--. 0
        ; if_
            (row.value ==:. rows - 1)
            [ scroll <-- scroll.value +:. 1 ]
            [ row <-- row.value +:. 1 ]
        ]
    in
    (* The row being cleared is the cursor's row, which [new_line] has just moved to. *)
    Always.(
      compile
        [ if_
            clearing.value
            [ write_enable <-- vdd
            ; write_column <-- clear_column.value
            ; clear_column <-- clear_column.value +:. 1
            ; when_ (clear_column.value ==:. columns - 1) [ clearing <-- gnd ]
            ]
            [ when_
                ~:(fifo.empty)
                [ take <-- vdd
                ; after_carriage_return <-- is '\r'
                ; if_
                    (reduce ~f:( &: ) [ character >=:. 0x20; character <=:. 0x7e ])
                    [ write_enable <-- vdd
                    ; write_column <-- column.value
                    ; write_character <-- character
                    ; if_
                        (column.value ==:. columns - 1)
                        new_line
                        [ column <-- column.value +:. 1 ]
                    ]
                  @@ elif
                       (is '\r' |: (is '\n' &: ~:(after_carriage_return.value)))
                       new_line
                  @@ elif
                       (reduce
                          ~f:( &: )
                          [ is '\b' |: (character ==:. 0x7f); column.value <>:. 0 ])
                       [ column <-- column.value -:. 1
                       ; write_enable <-- vdd
                       ; write_column <-- column.value -:. 1
                       ]
                       []
                ]
            ]
        ]);
    take_byte <== take.value;
    { write =
        { Write.row = buffer_row row.value
        ; column = write_column.value
        ; character = write_character.value
        ; enable = write_enable.value
        }
    ; scroll = scroll.value
    ; ready = ~:(fifo.full)
    }
  ;;
end
