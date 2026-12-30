open! Core
open Hardcaml
open Quartzite
module Ufm = Quartzite_de10_lite.De10_lite.Device.Ufm

let device = "10M50DAF484C7G"
let fifty_mhz = { Clock.name = "clk"; port = "clk"; frequency_hz = 50_000_000 }

module Harness = struct
  type t =
    { step : unit -> unit
    ; set : string -> int -> unit
    ; get : string -> int
    }
end

let start ?contents () =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let domain = Domain.create ~clock ~clear ~spec:fifty_mhz in
  let i = Ufm.I.map2 Ufm.I.port_names Ufm.I.port_widths ~f:Signal.input in
  let o = Ufm.create ?contents (Scope.create ~flatten_design:true ()) ~device ~domain i in
  let outputs = Ufm.O.(to_list (map2 port_names o ~f:Signal.output)) in
  let sim = Cyclesim.create (Circuit.create_exn ~name:"ufm" outputs) in
  let set name value =
    let port = Cyclesim.in_port sim name in
    port := Bits.of_int ~width:(Bits.width !port) value
  in
  let get name = Bits.to_int !(Cyclesim.out_port ~clock_edge:Before sim name) in
  let step () = Cyclesim.cycle sim in
  let t = { Harness.step; set; get } in
  set "clear" 1;
  List.iter (List.range 0 20) ~f:(fun _ -> step ());
  set "clear" 0;
  t
;;

(* Cycles until [name] is high on that cycle. *)
let wait (t : Harness.t) name =
  let rec go n =
    if n > 20_000 then raise_s [%message "Timed out" (name : string)];
    t.step ();
    if t.get name = 1 then n else go (n + 1)
  in
  go 1
;;

let request (t : Harness.t) name =
  let (_ : int) = wait t "ready" in
  t.set name 1;
  t.step ();
  t.set name 0
;;

let read t address =
  t.Harness.set "address" address;
  request t "read";
  let (_ : int) = wait t "readdata_valid" in
  t.get "readdata"
;;

let finish t what =
  let cycles = wait t "finished" in
  printf
    "%s: %s%s\n"
    what
    (if t.Harness.get "failed" = 1 then "failed" else "ok")
    (if cycles > 1_000 then ", one cycle a word" else "")
;;

let write t address value =
  t.Harness.set "address" address;
  t.set "writedata" value;
  request t "write";
  finish t (sprintf "write %04x <- %08x" address value)
;;

let erase t sector =
  t.Harness.set "erase_sector" sector;
  request t "erase";
  finish t (sprintf "erase %d" sector)
;;

let show t address = printf "read  %04x -> %08x\n" address (read t address)

let%expect_test "writes clear bits, and a write that would set one fails" =
  let t = start () in
  show t 5;
  List.iter
    [ 0xFFFF00FF; 0xFF0000FF; 0xFFFFFFFF; 0x12345678; 0x12345678 ]
    ~f:(fun value ->
      write t 5 value;
      show t 5);
  [%expect
    {|
    read  0005 -> ffffffff
    write 0005 <- ffff00ff: ok
    read  0005 -> ffff00ff
    write 0005 <- ff0000ff: ok
    read  0005 -> ff0000ff
    write 0005 <- ffffffff: failed
    read  0005 -> ff0000ff
    write 0005 <- 12345678: failed
    read  0005 -> 12000078
    write 0005 <- 12345678: failed
    read  0005 -> 12000078
    |}]
;;

let%expect_test "an erase clears its own sector up to the edges" =
  let t = start () in
  let edges = [ 0; 0x1FFF; 0x2000; 0x3FFF ] in
  List.iter edges ~f:(fun address -> write t address address);
  List.iter [ 1; 0 ] ~f:(fun sector ->
    erase t sector;
    List.iter edges ~f:(show t));
  [%expect
    {|
    write 0000 <- 00000000: ok
    write 1fff <- 00001fff: ok
    write 2000 <- 00002000: ok
    write 3fff <- 00003fff: ok
    erase 1: ok, one cycle a word
    read  0000 -> 00000000
    read  1fff -> 00001fff
    read  2000 -> ffffffff
    read  3fff -> ffffffff
    erase 0: ok, one cycle a word
    read  0000 -> ffffffff
    read  1fff -> ffffffff
    read  2000 -> ffffffff
    read  3fff -> ffffffff
    |}]
;;

let%expect_test "contents are there at power-up, and survive a clear" =
  let t = start ~contents:[ 0, 0xCAFE; 0x3FFF, 7 ] () in
  write t 1 0x55;
  t.set "clear" 1;
  t.step ();
  t.set "clear" 0;
  List.iter [ 0; 1; 2; 0x3FFF ] ~f:(show t);
  [%expect
    {|
    write 0001 <- 00000055: ok
    read  0000 -> 0000cafe
    read  0001 -> 00000055
    read  0002 -> ffffffff
    read  3fff -> 00000007
    |}]
;;

let%expect_test "a request while busy is ignored, and a read is taken before a write" =
  let t = start () in
  t.set "address" 3;
  t.set "writedata" 0;
  t.set "read" 1;
  request t "write";
  t.set "read" 0;
  (* The read is running *)
  t.set "write" 1;
  t.step ();
  t.set "write" 0;
  show t 3;
  [%expect {| read  0003 -> ffffffff |}]
;;

let build ?contents ?(flatten = true) spec () =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  Ufm.create
    ?contents
    (Scope.create ~flatten_design:flatten ())
    ~device
    ~domain:(Domain.create ~clock ~clear ~spec)
    (Ufm.I.map Ufm.I.port_widths ~f:Signal.zero)
;;

let%expect_test "a clock too fast and contents out of range are refused" =
  List.iter
    [ build { fifty_mhz with frequency_hz = 120_000_000 }
    ; build ~contents:[ 0x4000, 0 ] fifty_mhz
    ]
    ~f:(fun build ->
      match build () with
      | (_ : Signal.t Ufm.O.t) -> print_endline "Unexpectedly built a user flash"
      | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("The user flash cannot run on a clock this fast"
     (clock ((name clk) (port clk) (frequency_hz 120000000)))
     (max_clock_hz 116000000) (hint "make a slower domain with the PLL"))
    ("The user flash has no such word" (address 16384) (words 16384))
    |}]
;;

let%expect_test "the project gets one configuration mode, and no way to write its flash" =
  let (_ : Signal.t Ufm.O.t), inputs =
    Build_inputs.collect (build ~flatten:false fifty_mhz)
  in
  List.iter (Build_inputs.assignments inputs) ~f:(fun (name, value) ->
    printf "%s %s\n" name value);
  List.iter (Build_inputs.files_to_write inputs) ~f:(fun (name, contents) ->
    printf "%s:\n" name;
    String.split_lines contents
    |> List.filter ~f:(fun line ->
      List.exists [ "CONFIGURATION_MODE"; "SECTOR_ACCESS_MODE" ] ~f:(fun substring ->
        String.is_substring line ~substring))
    |> List.iter ~f:print_endline);
  [%expect
    {|
    INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"
    QSYS_FILE user_flash.qsys
    user_flash.qsys:
      <parameter name="CONFIGURATION_MODE" value="Single Uncompressed Image with Memory Initialization" />
      <parameter name="SECTOR_ACCESS_MODE" value="Read and write,Read and write,Hidden,Hidden,Hidden" />
    |}]
;;
