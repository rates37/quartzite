(* The host side of probe_counter: reads the probes and writes the [rate] source of the
   running design.

   Run it after 'make program':

   {v
     dune exec examples/de10_lite/probe_counter/host.exe -- -dir examples/de10_lite/probe_counter/build
   v}

   It reads [count] a second apart at rate 1, sets [rate] to 16, and reads it again. The
   LEDs count 16 times faster from then on. *)

open! Core
open Hardcaml
open Quartzite

let count_per_second host =
  let open Or_error.Let_syntax in
  let%bind before = Probe.Host.get host "count" in
  Core_unix.sleep 1;
  let%map after = Probe.Host.get host "count" in
  let width = Bits.width before in
  (Bits.to_int after - Bits.to_int before) land ((1 lsl width) - 1)
;;

let run ~quartus_root ~dir ~rate =
  let open Or_error.Let_syntax in
  let%bind toolchain = Toolchain.find ?hint:quartus_root () in
  let start = Time_ns.now () in
  let%bind host = Probe.Host.connect toolchain ~dir () in
  printf
    "Connected in %s. Probes and sources: %s\n%!"
    (Time_ns.Span.to_string_hum (Time_ns.diff (Time_ns.now ()) start))
    (String.concat ~sep:", " (Probe.Host.list host));
  let result =
    let%bind () = Probe.Host.set host "rate" (Bits.of_int ~width:8 1) in
    let%bind slow = count_per_second host in
    printf "rate 1: count rose by %d in a second\n%!" slow;
    let%bind () = Probe.Host.set host "rate" (Bits.of_int ~width:8 rate) in
    let%bind fast = count_per_second host in
    printf "rate %d: count rose by %d in a second\n%!" rate fast;
    let reads = 100 in
    let start = Time_ns.now () in
    (* In order: [List.init] calls its function from the last index to the first. *)
    let%bind cycles =
      List.fold (List.range 0 reads) ~init:(Ok []) ~f:(fun acc (_ : int) ->
        let%bind acc = acc in
        let%map value = Probe.Host.get host "cycles" in
        value :: acc)
      |> Or_error.map ~f:List.rev
    in
    let span = Time_ns.diff (Time_ns.now ()) start in
    printf
      "cycles: %d, then %d. %s per read, over %d\n%!"
      (Bits.to_int (List.hd_exn cycles))
      (Bits.to_int (List.last_exn cycles))
      (Time_ns.Span.to_string_hum Time_ns.Span.(span / Float.of_int reads))
      reads;
    Ok ()
  in
  Probe.Host.close host;
  result
;;

let () =
  Command.basic
    ~summary:"Read the probes and write the rate source of the probe_counter design"
    (let%map_open.Command quartus_root =
       flag "-quartus-root" (optional string) ~doc:"DIR the Quartus install to use"
     and dir =
       flag
         "-dir"
         (required string)
         ~doc:"DIR the project directory the design was built in"
     and rate =
       flag "-rate" (optional_with_default 16 int) ~doc:"N the rate to set (default 16)"
     in
     fun () -> Or_error.ok_exn (run ~quartus_root ~dir ~rate))
  |> Command_unix.run
;;
