open! Base
open Hardcaml
open Quartzite

module Axes = struct
  type 'a t =
    { x : 'a [@bits 16]
    ; y : 'a [@bits 16]
    ; z : 'a [@bits 16]
    }
  [@@deriving sexp_of, hardcaml]
end

module Range = struct
  type t =
    | G2
    | G4
    | G8
    | G16
  [@@deriving sexp_of, compare, enumerate]

  let code = function
    | G2 -> 0
    | G4 -> 1
    | G8 -> 2
    | G16 -> 3
  ;;

  let significant_bits t = 10 + code t
end

module Data_rate = struct
  type t =
    | Hz_12_5
    | Hz_25
    | Hz_50
    | Hz_100
    | Hz_200
    | Hz_400
  [@@deriving sexp_of, compare, enumerate]

  (* BW_RATE's rate code. *)
  let code = function
    | Hz_12_5 -> 0x7
    | Hz_25 -> 0x8
    | Hz_50 -> 0x9
    | Hz_100 -> 0xA
    | Hz_200 -> 0xB
    | Hz_400 -> 0xC
  ;;
end

let full_resolution = 0x08
let data_ready = 0x80
let measure = 0x08

(* DATA_FORMAT goes first. Its SPI bit (0 here) selects 4-wire SPI, and a write reaches the
   chip in either mode, so this write also undoes 3-wire mode left by an earlier design.

   POWER_CTL goes last. The chip powers up in standby, where it makes no samples, its data
   registers read 0, and DATA_READY never rises. Without this write the axes read 0. *)
let init_writes ~range ~data_rate =
  [ 0x31, full_resolution lor Range.code range
  ; 0x2C, Data_rate.code data_rate
  ; 0x2E, data_ready
  ; 0x2D, measure
  ]
;;

(* Read, multi-byte, from DATAX0. *)
let read_axes = 0xC0 lor 0x32
let sclk_hz = 2_000_000
let cs_high_ns = 200.

module Make (Config : sig
    val pins : Pin.t list
  end) =
struct
  module I = struct
    type 'a t =
      { sdo : 'a [@rtlname "g_sensor_sdo"]
      ; int : 'a [@bits 2] [@rtlname "g_sensor_int"]
      }
    [@@deriving sexp_of, hardcaml]
  end

  module O = struct
    type 'a t =
      { cs_n : 'a [@rtlname "g_sensor_cs_n"]
      ; sclk : 'a [@rtlname "g_sensor_sclk"]
      ; sdi : 'a [@rtlname "g_sensor_sdi"]
      }
    [@@deriving sexp_of, hardcaml]
  end

  let () =
    let widths = I.to_list I.port_names_and_widths @ O.to_list O.port_names_and_widths in
    List.iter widths ~f:(fun (port, width) ->
      let pins =
        List.count Config.pins ~f:(fun (pin : Pin.t) -> String.equal pin.port port)
      in
      if pins <> width
      then
        raise_s
          [%message
            "The ADXL345 pins do not match the ports"
              (port : string)
              (width : int)
              (pins : int)]);
    List.iter Config.pins ~f:(fun (pin : Pin.t) ->
      if not (List.Assoc.mem widths pin.port ~equal:String.equal)
      then raise_s [%message "An ADXL345 pin is on no port" (pin : Pin.t)])
  ;;

  let pin_of name =
    List.filter Config.pins ~f:(fun (pin : Pin.t) ->
      String.is_prefix pin.port ~prefix:name)
  ;;

  let pin_groups = [ "accelerometer", Config.pins ]

  let sdc_constraints =
    [ Sdc.false_path_to_pins
        (List.concat_map [ "g_sensor_cs_n"; "g_sensor_sclk"; "g_sensor_sdi" ] ~f:pin_of)
    ; Sdc.false_path_from_pins
        (List.concat_map [ "g_sensor_sdo"; "g_sensor_int" ] ~f:pin_of)
    ]
  ;;

  let tristate_ports = []

  let create ?(range = Range.G2) ?(data_rate = Data_rate.Hz_100) (domain : Domain.t) ~pins
    =
    let open Signal in
    let clock_hz = domain.spec.frequency_hz in
    if clock_hz < 16_000_000
    then
      raise_s
        [%message "The ADXL345 driver needs a clock of at least 16 MHz" (clock_hz : int)];
    let half_period = (clock_hz + (2 * sclk_hz) - 1) / (2 * sclk_hz) in
    let gap =
      Float.iround_up_exn (cs_high_ns *. Float.of_int clock_hz /. 1e9) |> Int.max 1
    in
    let spec = Domain.reg_spec domain in
    let writes = init_writes ~range ~data_rate in
    let init_bytes =
      List.concat_map writes ~f:(fun (address, value) -> [ address; value ])
    in
    let open Always in
    let index = Variable.reg spec ~width:3 in
    let data = Variable.reg spec ~width:48 in
    let pending = Variable.reg spec ~width:1 in
    let valid = Variable.reg spec ~width:1 in
    let start = Variable.wire ~default:gnd in
    let tx = Variable.wire ~default:(zero 8) in
    let last = Variable.wire ~default:gnd in
    let int1 = pipeline spec ~n:2 (lsb pins.I.int) in
    let module State = struct
      type t =
        | Configure
        | Await
        | Read
        | Publish
      [@@deriving sexp_of, compare, enumerate]
    end
    in
    let state = State_machine.create (module State) spec in
    let spi, spi_pins =
      Spi_master.create
        spec
        ~half_period
        ~gap
        ~start:start.value
        ~last:last.value
        ~tx:tx.value
        ~miso:pins.sdo
    in
    (* A byte goes out once: [pending] is set when [start] is taken and cleared when the
       byte is done and [index] moves on with it. *)
    let send ~byte ~is_last =
      [ start <-- ~:(pending.value)
      ; tx <-- byte
      ; last <-- is_last
      ; when_ (spi.ready &: ~:(pending.value)) [ pending <-- vdd ]
      ]
    in
    compile
      [ valid <-- gnd
      ; when_ spi.done_ [ pending <-- gnd ]
      ; state.switch
          [ ( Configure
            , send
                ~byte:(mux index.value (List.map init_bytes ~f:(of_int ~width:8)))
                ~is_last:(lsb index.value)
              @ [ when_
                    spi.done_
                    [ index <-- index.value +:. 1
                    ; when_
                        (index.value ==:. List.length init_bytes - 1)
                        [ index <--. 0; state.set_next Await ]
                    ]
                ] )
          ; Await, [ when_ (int1 &: spi.ready) [ index <--. 0; state.set_next Read ] ]
          ; ( Read
            , send
                ~byte:(mux2 (index.value ==:. 0) (of_int ~width:8 read_axes) (zero 8))
                ~is_last:(index.value ==:. 6)
              @ [ when_
                    spi.done_
                    [ index <-- index.value +:. 1
                    ; (* Each byte goes in at the top so DATAX0 ends at the bottom. *)
                      when_
                        (index.value <>:. 0)
                        [ data <-- spi.rx @: drop_bottom data.value 8 ]
                    ; when_ (index.value ==:. 6) [ state.set_next Publish ]
                    ]
                ] )
          ; (* INT1 falls once CS rises after the read. [Await] also waits for the SPI
               master, which is not ready until CS has stayed high for its gap, so INT1 is
               already low when [Await] reads it. *)
            Publish, [ valid <-- vdd; state.set_next Await ]
          ]
      ];
    let bits = Range.significant_bits range in
    let axis n = sresize (sel_bottom data.value.:[(16 * n) + 15, 16 * n] bits) 16 in
    ( { With_valid.valid = valid.value
      ; value = { Axes.x = axis 0; y = axis 1; z = axis 2 }
      }
    , { O.cs_n = spi_pins.cs_n; sclk = spi_pins.sclk; sdi = spi_pins.mosi } )
  ;;

  module Model = struct
    let model chip (o : Bits.t ref O.t) (i : Bits.t ref I.t) =
      Adxl345_model.step
        chip
        ~cs_n:(Bits.to_bool !(o.cs_n))
        ~sclk:(Bits.to_bool !(o.sclk))
        ~sdi:(Bits.to_bool !(o.sdi));
      i.sdo := Bits.of_bool (Adxl345_model.sdo chip);
      i.int
      := Bits.(of_bool (Adxl345_model.int2 chip) @: of_bool (Adxl345_model.int1 chip))
    ;;
  end
end
