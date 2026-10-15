(* The host side of jtag_registers: reads and writes the running design over JTAG.

   Run it after 'make program':

   {v
     dune exec examples/de2_115/jtag_registers/host.exe [-- -quartus-root DIR]
   v}

   It walks a light across the LEDs, reads the switches, round-trips the block RAM and
   prints how long each kind of access took. *)

open! Core
open Hardcaml
open Quartzite
module Jtag_registers = Jtag_registers_de2_115.Jtag_registers

let registers = Jtag_registers.registers ~switches:() ~magic_value:()

let time f =
  let start = Time_ns.now () in
  let result = f () in
  result, Time_ns.diff (Time_ns.now ()) start
;;

let per_access span ~count = Time_ns.Span.(span / Float.of_int count)

let run ~quartus_root =
  let open Or_error.Let_syntax in
  let%bind toolchain = Toolchain.find ?hint:quartus_root () in
  let master, startup = time (fun () -> Jtag_master.connect toolchain ()) in
  let%bind master = master in
  printf
    "Connected to %s in %s\n%!"
    (Jtag_master.service_path master)
    (Time_ns.Span.to_string_hum startup);
  let result =
    let%bind magic = Jtag_master.read_register master registers "magic" in
    let%bind () =
      if Bits.to_int magic = Jtag_registers.magic
      then Ok ()
      else
        Or_error.error_s
          [%message
            "The board is not running jtag_registers"
              ~magic:(Bits.to_int magic : int)
              ~expected:(Jtag_registers.magic : int)]
    in
    let%bind switches = Jtag_master.read_register master registers "switches" in
    printf "Switches: %s\n%!" (Bits.to_bstr switches);
    let num_leds = Jtag_registers.Board.num_leds in
    let%bind () =
      (* One write at a time, in order. [List.init] would call its function from the
         last LED to the first. *)
      let rec walk k =
        if k = num_leds
        then Ok ()
        else (
          let%bind () =
            Jtag_master.write_register
              master
              registers
              "leds"
              (Bits.of_int ~width:num_leds (1 lsl k))
          in
          Core_unix.nanosleep 0.1 |> (ignore : float -> unit);
          walk (k + 1))
      in
      walk 0
    in
    let pattern = Bits.of_int ~width:num_leds 0b1010101010 in
    let%bind () = Jtag_master.write_register master registers "leds" pattern in
    let%bind leds = Jtag_master.read_register master registers "leds" in
    printf
      "LEDs read back as %s after writing %s\n%!"
      (Bits.to_bstr leds)
      (Bits.to_bstr pattern);
    let%bind () =
      Jtag_master.write_register master registers "scratch" (Bits.of_int ~width:32 0xC0DE)
    in
    let count = 200 in
    let reads, read_span =
      time (fun () ->
        List.init count ~f:(fun _ -> Jtag_master.read32 master ~address:0) |> Or_error.all)
    in
    let%bind (_ : int list) = reads in
    let words = Jtag_registers.ram_words in
    let state = Random.State.make [| 23 |] in
    let data = Array.init words ~f:(fun _ -> Random.State.bits state land 0xFFFF_FFFF) in
    let written, write_span =
      time (fun () ->
        Jtag_master.write_memory master ~address:Jtag_registers.ram_base data)
    in
    let%bind () = written in
    let read, block_read_span =
      time (fun () ->
        Jtag_master.read_memory master ~address:Jtag_registers.ram_base ~words)
    in
    let%bind read = read in
    let mismatches = Array.counti data ~f:(fun i expected -> read.(i) <> expected) in
    printf "Block RAM: %d words written and read back, %d mismatches\n" words mismatches;
    printf
      "read32: %s per access, over %d\n"
      (Time_ns.Span.to_string_hum (per_access read_span ~count))
      count;
    printf "write_memory of %d words: %s\n" words (Time_ns.Span.to_string_hum write_span);
    printf
      "read_memory of %d words: %s\n%!"
      words
      (Time_ns.Span.to_string_hum block_read_span);
    if mismatches = 0
    then Ok ()
    else Or_error.error_s [%message "Block RAM did not round-trip" (mismatches : int)]
  in
  Jtag_master.close master;
  result
;;

let () =
  Command.basic
    ~summary:"Read and write the jtag_registers design over JTAG"
    (let%map_open.Command quartus_root =
       flag "-quartus-root" (optional string) ~doc:"DIR the Quartus install to use"
     in
     fun () -> Or_error.ok_exn (run ~quartus_root))
  |> Command_unix.run
;;
