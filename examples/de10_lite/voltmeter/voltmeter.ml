(* A voltmeter on the DE10-Lite's Arduino analogue pins, through the MAX 10's on-die ADC.

   - SW2:SW0 pick the pin, A0 to A5. 6 and 7 read A5
   - HEX3:HEX0 show that pin's voltage in volts, 0 to 5, e.g., 3.300
   - HEX5:HEX4 show the die temperature in degrees Celsius, 0 to 99
   - The LEDs light a bar, one LED per half volt

   Each reading on the displays is the mean of 256, and they change four times a second.
   A display that changed with every conversion would blur its last digits.

   The ADC is a device feature. [De10_lite.Device.Adc] does not exist on a board without
   one, so this design does not compile for it. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Adc = De10_lite.Device.Adc
open Board

let pins = List.init 6 ~f:De10_lite.arduino_analog

let pin_full_scale_millivolts =
  Adc.reference_millivolts * De10_lite.arduino_analog_divider
;;

let channels = pins @ [ Adc_intf.Channel.Temperature_sensor ]

(* [index] picks one of [values]. An index past the end reads the last. *)
let pick index values =
  let last = List.last_exn values in
  let padded =
    values @ List.init ((1 lsl width index) - List.length values) ~f:(fun _ -> last)
  in
  mux index padded
;;

(* The mean of [samples_per_update] readings of [sample], taken evenly over each period
   of [update_hz], held until the next one is ready. Readings start once [sample] is
   valid, and the result is valid from the first mean on. *)
let samples_per_update = 256

let average ~domain ~update_hz (sample : Signal.t With_valid.t) =
  let spec = Domain.reg_spec domain in
  let value = sample.value in
  let tick =
    Utilities.With_domain.strobe_hz
      ~domain
      ~hz:(update_hz *. Float.of_int samples_per_update)
    &: sample.valid
  in
  let count_bits = Int.ceil_log2 samples_per_update in
  let sum_bits = width value + count_bits in
  let count = reg_fb spec ~enable:tick ~width:count_bits ~f:(fun count -> count +:. 1) in
  let last = count ==:. samples_per_update - 1 in
  let sum = wire sum_bits in
  let next = sum +: uresize value sum_bits in
  sum <== reg spec ~enable:tick (mux2 last (zero sum_bits) next);
  { With_valid.valid = reg spec ~enable:(tick &: last) vdd
  ; value = reg spec ~enable:(tick &: last) (drop_bottom next count_bits)
  }
;;

(* [update_hz] is how often the displays change. A test raises it so a simulation sees
   an update in a few thousand cycles. *)
let create ?stimulus ?(update_hz = 4.0) scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let adc_clock =
    Domain.create ~clock:i.other_clocks.adc ~clear:i.clear ~spec:De10_lite.adc_clk
  in
  let samples =
    Adc.scan ?stimulus scope ~device:De10_lite.device ~domain ~adc_clock ~channels
  in
  let pin_samples, temperature =
    List.split_n samples (List.length pins) |> fun (pins, rest) -> pins, List.hd_exn rest
  in
  let selected =
    { With_valid.valid =
        pick
          (select i.switches 2 0)
          (List.map pin_samples ~f:(fun (s : Signal.t With_valid.t) -> s.valid))
    ; value =
        pick
          (select i.switches 2 0)
          (List.map pin_samples ~f:(fun (s : Signal.t With_valid.t) -> s.value))
    }
  in
  let average = average ~domain ~update_hz in
  (* The voltage at the header pin, before the board's divider. *)
  let pin = average selected in
  let millivolts =
    let at_adc = Adc.to_millivolts pin.value in
    uresize at_adc (width at_adc + 2) *: of_int ~width:2 De10_lite.arduino_analog_divider
    |> fun pin -> uresize pin (Int.ceil_log2 (pin_full_scale_millivolts + 1))
  in
  let temperature = average temperature in
  let celsius = Adc.to_celsius temperature.value in
  (* 0 to 99: a cold die reads 0. *)
  let shown_celsius =
    mux2
      (msb celsius)
      (zero 7)
      (mux2 (celsius >+. 99) (of_int ~width:7 99) (lsbs celsius))
  in
  let volts_digits =
    match Seven_segment.display_decimal ~digits:4 millivolts with
    | [ thousandths; hundredths; tenths; units ] ->
      [ thousandths; hundredths; tenths; Seven_segment.with_decimal_point units vdd ]
    | _ -> assert false
  in
  (* LED n lights above n tenths of full scale, so 0 V lights none and full scale all. *)
  let bar =
    concat_lsb
      (List.init num_leds ~f:(fun led ->
         millivolts >:. led * pin_full_scale_millivolts / num_leds))
  in
  { empty_output with
    leds = bar
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, volts_digits
        ; ( 4
          , Seven_segment.display_decimal
              ~digits:2
              (mux2 temperature.valid shown_celsius (zero 7)) )
        ]
  }
;;
