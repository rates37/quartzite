open! Core
open Voltmeter
open Board

let%expect_test "SW2:SW0 pick the pin, and the die temperature shows beside it" =
  let stimulus =
    [ Quartzite_de10_lite.De10_lite.arduino_analog 0, [ 2703 ]
    ; Quartzite_de10_lite.De10_lite.arduino_analog 1, [ 4095 ]
    ; Temperature_sensor, [ 3688 ]
    ]
  in
  (* 50,000 updates a second: one every 1,000 cycles at 50 MHz. *)
  let sim = Sim.create (create ~stimulus ~update_hz:50_000.0) in
  Sim.release_reset sim;
  List.iter
    [ "A0, 2703", 0; "A1, full scale", 1; "A2, nothing on it", 2 ]
    ~f:(fun (name, pin) ->
      Sim.set_switches sim pin;
      Sim.cycles sim 3_000;
      let points =
        List.filter (List.range 0 num_seven_segment) ~f:(fun digit ->
          Quartzite.Seven_segment.decimal_point_is_lit (Sim.Physical.display sim digit))
      in
      printf
        "%s:\n%s\npoints lit on HEX%s\n"
        name
        (Sim.to_string sim)
        (String.concat ~sep:", HEX" (List.map points ~f:Int.to_string)));
  [%expect
    {|
    A0, 2703:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○●●●●●●●
    KEY   [ ] [ ]         HEX   [2][0][3][2][9][8]

    points lit on HEX3
    A1, full scale:
    SW    ▼▼▼▼▼▼▼▼▼▲      LEDR  ●●●●●●●●●●
    KEY   [ ] [ ]         HEX   [2][0][4][9][9][8]

    points lit on HEX3
    A2, nothing on it:
    SW    ▼▼▼▼▼▼▼▼▲▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [2][0][0][0][0][0]

    points lit on HEX3
    |}]
;;

let%expect_test "the displays change once per update at most, and start at zero" =
  let stimulus =
    [ Quartzite_de10_lite.De10_lite.arduino_analog 0, [ 1000; 3000; 2000 ]
    ; Temperature_sensor, [ 3688; 3680 ]
    ]
  in
  (* One update every 1,000 cycles. *)
  let sim = Sim.create (create ~stimulus ~update_hz:50_000.0) in
  Sim.release_reset sim;
  let reading () =
    Array.to_list (Sim.displays sim) |> List.filter_map ~f:Fn.id |> String.of_char_list
  in
  let first = reading () in
  let readings =
    List.init 50 ~f:(fun _ ->
      Sim.cycles sim 100;
      reading ())
  in
  let changes =
    List.count
      (List.zip_exn (first :: List.drop_last_exn readings) readings)
      ~f:(fun (a, b) -> not (String.equal a b))
  in
  print_s
    [%message
      "5,000 cycles"
        ~first:(String.rev first : string)
        ~(changes : int)
        ~at_most:(5 : int)];
  [%expect {| ("5,000 cycles" (first 000000) (changes 4) (at_most 5)) |}]
;;
