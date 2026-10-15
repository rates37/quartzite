open! Core
open Hardcaml
open Gpio_loopback_de2_115.Gpio_loopback
open Board

let show sim what =
  let leds = Sim.leds sim in
  printf "%-26s LED0=%b LED1=%b\n" what leds.(0) leds.(1)
;;

(* A change reaches the LEDs three cycles later: one for the header model to read the
   driven pin, and two for the synchronizer. *)
let latency = 3

let%expect_test "with a jumper, LED 0 follows SW0" =
  let sim = Sim.create_simple create in
  (* The pull-up, which the simulation does not model. *)
  let header = Gpio.Sim.create ~undriven:true () in
  Sim.attach sim (fun o i -> Gpio.Sim.model header o.gpio i.gpio);
  Sim.release_reset sim;
  show sim "no jumper, SW0 down";
  Gpio.Sim.jumper header (Gpio.Pin.of_index 0) (Gpio.Pin.of_index 1);
  Sim.cycles sim latency;
  show sim "jumper, SW0 down";
  Sim.set_switch sim 0 true;
  Sim.cycles sim (latency - 1);
  show sim "jumper, SW0 just up";
  Sim.cycles sim 1;
  show sim "jumper, SW0 up";
  [%expect
    {|
    no jumper, SW0 down        LED0=true LED1=false
    jumper, SW0 down           LED0=false LED1=false
    jumper, SW0 just up        LED0=false LED1=false
    jumper, SW0 up             LED0=true LED1=true
    |}]
;;

let%expect_test "only GPIO 0 is driven" =
  let sim = Sim.create_simple create in
  Sim.release_reset sim;
  Sim.set_switch sim 0 true;
  Sim.cycles sim 1;
  let o = (Sim.Physical.peripheral_outputs sim).gpio in
  printf "oe=%s\n" (Bits.to_bstr !(o.oe));
  [%expect {| oe=000000000000000000000000000000000001 |}]
;;
