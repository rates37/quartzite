open! Core
open Hardcaml
open Quartzite
module Adxl345 = Quartzite_drivers.Adxl345
module Model = Quartzite_drivers.Adxl345_model
module Accelerometer = Quartzite_de10_lite.Peripherals.Accelerometer

let clock_hz = 50_000_000

let print_transactions chip =
  List.iter (Model.transactions chip) ~f:(fun transaction ->
    let kind, address, data =
      match transaction with
      | Write { address; data } -> "write", address, data
      | Read { address; data } -> "read ", address, data
    in
    printf
      "%s 0x%02X: %s\n"
      kind
      address
      (String.concat ~sep:" " (List.map data ~f:(sprintf "%02X"))))
;;

(* The driver against the model, with the cycles run so far. [sample] runs until the next
   [valid] and returns the axes as signed ints. *)
let harness ?range ?data_rate () =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain =
    Domain.create
      ~clock
      ~clear
      ~spec:{ Clock.name = "clk50"; port = "clock"; frequency_hz = clock_hz }
  in
  let pins = Accelerometer.I.Of_signal.inputs () in
  let axes, pins_out = Accelerometer.create ?range ?data_rate domain ~pins in
  let circuit =
    Circuit.create_exn
      ~name:"adxl345"
      ((Signal.output "valid" axes.valid
        :: Adxl345.Axes.to_list (Adxl345.Axes.Of_signal.outputs axes.value))
       @ Accelerometer.O.to_list (Accelerometer.O.Of_signal.outputs pins_out))
  in
  let sim = Cyclesim.create circuit in
  let chip = Model.create ~clock_hz () in
  let o = Accelerometer.O.map Accelerometer.O.port_names ~f:(Cyclesim.out_port sim) in
  let i = Accelerometer.I.map Accelerometer.I.port_names ~f:(Cyclesim.in_port sim) in
  let valid = Cyclesim.out_port sim "valid" in
  let axes = Adxl345.Axes.map Adxl345.Axes.port_names ~f:(Cyclesim.out_port sim) in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  Cyclesim.cycle sim;
  Cyclesim.in_port sim "clear" := Bits.gnd;
  let cycles = ref 0 in
  let sample () =
    Cyclesim.cycle sim;
    incr cycles;
    Accelerometer.Model.model chip o i;
    let limit = !cycles + 1_000_000 in
    while not (Bits.to_bool !valid) do
      if !cycles >= limit
      then (
        print_transactions chip;
        raise_s
          [%message "No sample in 1,000,000 cycles" ~samples:(Model.samples chip : int)]);
      Cyclesim.cycle sim;
      incr cycles;
      Accelerometer.Model.model chip o i
    done;
    Adxl345.Axes.map axes ~f:(fun port -> Bits.to_sint !port)
  in
  chip, sample, cycles
;;

let%expect_test "the register writes, per range and rate" =
  List.iter
    [ Adxl345.Range.G2, Adxl345.Data_rate.Hz_100; G16, Hz_12_5; G4, Hz_400 ]
    ~f:(fun (range, data_rate) ->
      print_s
        [%message
          ""
            (range : Adxl345.Range.t)
            (data_rate : Adxl345.Data_rate.t)
            ~writes:
              (List.map (Adxl345.init_writes ~range ~data_rate) ~f:(fun (a, v) ->
                 sprintf "0x%02X <- 0x%02X" a v)
               : string list)]);
  [%expect
    {|
    ((range G2) (data_rate Hz_100)
     (writes ("0x31 <- 0x08" "0x2C <- 0x0A" "0x2E <- 0x80" "0x2D <- 0x08")))
    ((range G16) (data_rate Hz_12_5)
     (writes ("0x31 <- 0x0B" "0x2C <- 0x07" "0x2E <- 0x80" "0x2D <- 0x08")))
    ((range G4) (data_rate Hz_400)
     (writes ("0x31 <- 0x09" "0x2C <- 0x0C" "0x2E <- 0x80" "0x2D <- 0x08")))
    |}]
;;

let%expect_test "the init sequence and two samples, decoded by the model" =
  let chip, sample, cycles = harness ~data_rate:Hz_400 () in
  Model.set_acceleration chip ~x:0.5 ~y:(-1.0) ~z:0.25;
  let first = sample () in
  Model.set_acceleration chip ~x:(-0.25) ~y:0.0 ~z:1.0;
  let second = sample () in
  print_transactions chip;
  print_s [%message (first : int Adxl345.Axes.t) (second : int Adxl345.Axes.t)];
  printf
    "%d samples in %d cycles, POWER_CTL 0x%02X\n"
    (Model.samples chip)
    !cycles
    (Model.register chip 0x2D);
  [%expect
    {|
    write 0x31: 08
    write 0x2C: 0C
    write 0x2E: 80
    write 0x2D: 08
    read  0x32: 80 00 00 FF 40 00
    read  0x32: C0 FF 00 00 00 01
    ((first ((x 128) (y -256) (z 64))) (second ((x -64) (y 0) (z 256))))
    2 samples in 253235 cycles, POWER_CTL 0x08
    |}]
;;

let%expect_test "each range's bits, with the counts clamped at full scale" =
  List.iter [ Adxl345.Range.G2; G16 ] ~f:(fun range ->
    let chip, sample, _ = harness ~range ~data_rate:Hz_400 () in
    Model.set_acceleration chip ~x:(-3.5) ~y:3.0 ~z:20.0;
    print_s [%message (range : Adxl345.Range.t) ~axes:(sample () : int Adxl345.Axes.t)]);
  [%expect
    {|
    ((range G2) (axes ((x -512) (y 511) (z 511))))
    ((range G16) (axes ((x -896) (y 768) (z 4095))))
    |}]
;;

let%expect_test "the model refuses CS falling with SCLK low" =
  let chip = Model.create ~clock_hz () in
  Model.step chip ~cs_n:true ~sclk:false ~sdi:false;
  (match Model.step chip ~cs_n:false ~sclk:false ~sdi:false with
   | () -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("The ADXL345 model saw the pins do what the chip does not allow"
      (rule
        "CS changed with SCLK low; the chip runs SPI mode 3, with SCLK idle high")
      (cycle 1))
    |}]
;;

let%expect_test "the driver refuses a clock under 16 MHz" =
  let domain =
    Domain.create
      ~clock:(Signal.input "clock" 1)
      ~clear:(Signal.input "clear" 1)
      ~spec:{ Clock.name = "slow"; port = "clock"; frequency_hz = 10_000_000 }
  in
  (match Accelerometer.create domain ~pins:(Accelerometer.I.Of_signal.inputs ()) with
   | _ -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {| ("The ADXL345 driver needs a clock of at least 16 MHz" (clock_hz 10000000)) |}]
;;
