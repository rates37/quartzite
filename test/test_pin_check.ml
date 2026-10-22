open! Core
open Quartzite
module Drivers = Quartzite_drivers
module De10_pins = Quartzite_de10_lite.Pins
module De2_pins = Quartzite_de2_115.Pins

(* Each driver checks its pin table when its functor is applied. These apply each to a
   board's table with one pin missing, or one too many, and print what it raises. *)

let print_exn f =
  match f () with
  | () -> print_endline "no error"
  | exception exn -> print_s (Exn.sexp_of_t exn)
;;

let%expect_test "a pin table with a pin missing, on each driver" =
  print_exn (fun () ->
    let module _ = Drivers.Adxl345.Make (struct
        let pins = List.tl_exn De10_pins.accelerometer
      end)
    in
    ());
  print_exn (fun () ->
    let module _ = Drivers.Vga.Make (struct
        let red_bits = 4
        let green_bits = 4
        let blue_bits = 4

        module Dac = Drivers.Vga.Resistor_ladder

        let pins = List.tl_exn De10_pins.vga
      end)
    in
    ());
  print_exn (fun () ->
    let module _ = Drivers.Sram.Make (struct
        let address_bits = 20
        let chip = Drivers.Sram.Chip.is61wv102416bll_10
        let pins = List.tl_exn De2_pins.sram
      end)
    in
    ());
  print_exn (fun () ->
    let module _ = Drivers.Sdram.Make (struct
        let data_bits = 16
        let row_bits = 13
        let column_bits = 10
        let bank_bits = 2
        let chips = 1
        let cas_latency = 3
        let chip = Drivers.Sdram.Chip.is42s16320d_7
        let pins = List.tl_exn De10_pins.sdram
      end)
    in
    ());
  [%expect
    {|
    ("A driver's pins do not match its ports" (driver ADXL345)
     (port g_sensor_cs_n) (width 1) (pins 0)
     (hint "the pin table needs one pin per bit of each port"))
    ("A driver's pins do not match its ports" (driver VGA) (port vga_r) (width 4)
     (pins 3) (hint "the pin table needs one pin per bit of each port"))
    ("A driver's pins do not match its ports" (driver SRAM) (port sram_addr)
     (width 20) (pins 19)
     (hint "the pin table needs one pin per bit of each port"))
    ("A driver's pins do not match its ports" (driver SDRAM) (port dram_addr)
     (width 13) (pins 12)
     (hint "the pin table needs one pin per bit of each port"))
    |}]
;;

let%expect_test "a pin on none of the driver's ports" =
  print_exn (fun () ->
    let module _ = Drivers.Sram.Make (struct
        let address_bits = 20
        let chip = Drivers.Sram.Chip.is61wv102416bll_10

        let pins =
          De2_pins.sram
          @ [ Pin.scalar ~port:"sram_spare" ~io_standard:Lvttl_3v3 "PIN_A1" ]
        ;;
      end)
    in
    ());
  [%expect
    {|
    ("A driver's pin is on none of its ports" (driver SRAM)
     (pin
      ((port sram_spare) (index ()) (location PIN_A1) (io_standard Lvttl_3v3)
       (current_strength ()) (slew_rate ())))
     (ports
      (sram_addr sram_ce_n sram_oe_n sram_we_n sram_ub_n sram_lb_n sram_dq)))
    |}]
;;
