open! Core
open Hardcaml
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

module Bus = Avalon.Mm.Make (struct
    let address_bits = 4
    let data_bits = 32
    let burst_bits = 1
  end)

module Registers = Avalon.Register_file.Make (Bus)
module Master = Jtag_master.On_board (Bus)

let registers ~switches =
  [ { Avalon.Register_file.name = "leds"; width = num_leds; access = `Read_write Fn.id }
  ; { name = "switches"; width = num_switches; access = `Read_only switches }
  ; { name = "command"; width = 8; access = `Write_only }
  ]
;;

let host_registers = registers ~switches:()

let design scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let leds, (_ : Signal.t) =
    Master.create scope domain ~slave:(fun m2s ->
      let s2m, written =
        Registers.create
          ~clock:i.clock
          ~clear:i.clear
          ~registers:(registers ~switches:i.switches)
          m2s
      in
      s2m, List.hd_exn written)
  in
  { empty_output with leds }
;;

let print_lines lines = List.iter lines ~f:print_endline

let print_error = function
  | Ok x -> print_s [%message "unexpected success" ~_:(x : Sexp.t)]
  | Error error -> print_s [%sexp (error : Error.t)]
;;

let%expect_test "the instance adds its Platform Designer system and JTAG pin constraints" =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit design in
  List.iter (Build_inputs.assignments build_inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, _) ->
    print_endline ("write " ^ name));
  print_lines
    (List.concat_map (Build_inputs.sdc_constraints build_inputs) ~f:Sdc.to_lines);
  [%expect
    {|
    set_global_assignment -name QSYS_FILE jtag_bridge.qsys
    set_global_assignment -name VERILOG_FILE de10_lite_top_pads.v
    write jtag_bridge.qsys
    write de10_lite_top_pads.v
    set_false_path -from [get_ports {altera_reserved_tdi altera_reserved_tms}]
    set_false_path -to [get_ports {altera_reserved_tdo}]
    |}]
;;

let%expect_test "the generated top level instantiates the system" =
  let buffer = Buffer.create 8192 in
  let (_ : Build_inputs.t) = Rtl_generator.generate design (To_buffer buffer) in
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(String.is_substring ~substring:"jtag_bridge")
  |> List.map ~f:String.strip
  |> print_lines;
  [%expect {| jtag_bridge |}]
;;

(* A slave the host only reads: nothing the master writes reaches a pin. Without
   [Probe.keep] in [Jtag_master], Hardcaml dropped the master from the Verilog. *)
let read_only_design scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let (), (_ : Signal.t) =
    Master.create scope domain ~slave:(fun m2s ->
      let s2m, (_ : Signal.t list) =
        Registers.create
          ~clock:i.clock
          ~clear:i.clear
          ~registers:
            [ { Avalon.Register_file.name = "switches"
              ; width = num_switches
              ; access = `Read_only i.switches
              }
            ]
          m2s
      in
      s2m, ())
  in
  empty_output
;;

let%expect_test "a master whose writes reach no pin is still instantiated" =
  let buffer = Buffer.create 8192 in
  let (_ : Build_inputs.t) = Rtl_generator.generate read_only_design (To_buffer buffer) in
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(String.is_substring ~substring:"jtag_bridge")
  |> List.map ~f:String.strip
  |> print_lines;
  [%expect {| jtag_bridge |}]
;;

let%expect_test "the .qsys takes the board's family, part, speed grade and clock" =
  let show family device clock_hz =
    Master.Hardware.qsys ~family ~device ~clock_hz
    |> String.split_lines
    |> List.filter ~f:(fun line ->
      List.exists
        [ "\"device\""; "deviceFamily"; "deviceSpeedGrade"; "clockFrequency\"" ]
        ~f:(fun substring -> String.is_substring line ~substring))
    |> List.map ~f:String.strip
    |> print_lines
  in
  show Max_10 "10M50DAF484C7G" 50_000_000;
  show Cyclone_iv_e "EP4CE115F29C7" 50_000_000;
  [%expect
    {|
    <parameter name="device" value="10M50DAF484C7G" />
    <parameter name="deviceFamily" value="MAX 10" />
    <parameter name="deviceSpeedGrade" value="7" />
    <parameter name="clockFrequency" value="50000000" />
    <parameter name="device" value="EP4CE115F29C7" />
    <parameter name="deviceFamily" value="Cyclone IV E" />
    <parameter name="deviceSpeedGrade" value="7" />
    <parameter name="clockFrequency" value="50000000" />
    |}]
;;

let%expect_test "in simulation the master is idle and the design still runs" =
  let sim = Sim.create design in
  Sim.release_reset sim;
  Sim.set_switches sim 0b1111111111;
  Sim.cycles sim 10;
  print_s [%message "" ~leds:(Sim.leds sim : bool array)];
  [%expect {| (leds (false false false false false false false false false false)) |}]
;;

let%expect_test "the master's data must be 32 bits" =
  let module Narrow = Avalon.Mm.Make (struct
      let address_bits = 4
      let data_bits = 16
      let burst_bits = 1
    end)
  in
  let module M = Jtag_master.On_board (Narrow) in
  let narrow scope (i : Signal.t I.t) =
    let (), (_ : Signal.t) =
      M.create scope (primary_domain i) ~slave:(fun _ ->
        ( { Narrow.Slave_to_master.readdata = Signal.zero 16
          ; readdatavalid = Signal.gnd
          ; waitrequest = Signal.gnd
          }
        , () ))
    in
    empty_output
  in
  (match Rtl_generator.circuit narrow with
   | (_ : _ * _ * _) -> print_endline "no error raised"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("The JTAG master's data is 32 bits wide" (data_bits 16)
     (hint "build the bus with data_bits = 32"))
    |}]
;;

let%expect_test "register addresses are byte addresses from the register list" =
  List.iter [ "leds"; "switches"; "command" ] ~f:(fun name ->
    printf
      "%s at 0x%x, or 0x%x in a file at 0x100\n"
      name
      (Jtag_master.register_address host_registers name)
      (Jtag_master.register_address ~base:0x100 host_registers name));
  [%expect
    {|
    leds at 0x0, or 0x100 in a file at 0x100
    switches at 0x4, or 0x104 in a file at 0x100
    command at 0x8, or 0x108 in a file at 0x100
    |}]
;;

let paths =
  [ "/devices/10M50DA(.|ES)|10M50DC@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master"
  ; "/devices/EP3C120|EP4CE115@1#USB-1/(link)/JTAG/(110:132 v1 #0)/phy_0/master"
  ]
;;

let%expect_test "a service path is picked by cable, and none or several is an error" =
  let show paths ~cable =
    match Jtag_master.select_service_path paths ~cable with
    | Ok path -> print_endline path
    | Error error -> print_s [%sexp (error : Error.t)]
  in
  show [ List.hd_exn paths ] ~cable:None;
  show paths ~cable:(Some "USB-1");
  show paths ~cable:None;
  show [] ~cable:None;
  [%expect
    {|
    /devices/10M50DA(.|ES)|10M50DC@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master
    /devices/EP3C120|EP4CE115@1#USB-1/(link)/JTAG/(110:132 v1 #0)/phy_0/master
    ("Several JTAG masters found"
     (found
      ("/devices/10M50DA(.|ES)|10M50DC@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master"
       "/devices/EP3C120|EP4CE115@1#USB-1/(link)/JTAG/(110:132 v1 #0)/phy_0/master"))
     (hint
      "pass ~cable with a part of the service path that picks one, e.g., USB-0"))
    ("No JTAG master found" (cable ()) (found ())
     (hint
      "program the board with a design that instantiates Jtag_master.Hardware, and check the board is powered"))
    |}]
;;

let%expect_test "master_read_32 replies parse as words" =
  print_s
    [%sexp (Jtag_master.parse_words "0x000003ff 0xdeadbeef\n" : int array Or_error.t)];
  print_s [%sexp (Jtag_master.parse_words "" : int array Or_error.t)];
  print_s [%sexp (Jtag_master.parse_words "0x01 oops" : int array Or_error.t)];
  [%expect
    {|
    (Ok (1023 3735928559))
    (Ok ())
    (Error ("Not a word in a master_read_32 reply" (word oops)))
    |}]
;;

let reply lines =
  let lines = ref lines in
  let others = ref [] in
  let result =
    System_console.read_reply
      ~next_line:(fun () ->
        match !lines with
        | [] -> None
        | line :: rest ->
          lines := rest;
          Some line)
      ~on_other_line:(fun line -> others := line :: !others)
  in
  print_s
    [%message "" (result : string Or_error.t) ~skipped:(List.rev !others : string list)]
;;

let%expect_test "a reply is read between the sentinels, past the banner and prompt" =
  print_string (System_console.wrap "get_service_paths master");
  reply
    [ "---- banner ----\r"
    ; "% @@QZ-BEGIN 0\r"
    ; "/devices/a/master\r"
    ; "/devices/b/master\r"
    ; "@@QZ-END\r"
    ; "never read"
    ];
  [%expect
    {|
    set __qz_status [catch {get_service_paths master} __qz_result]; puts "@@QZ-BEGIN $__qz_status"; puts $__qz_result; puts "@@QZ-END"
    ((result (Ok  "/devices/a/master\
                 \n/devices/b/master"))
     (skipped ("---- banner ----")))
    |}]
;;

let%expect_test "a TCL error and an early exit are errors" =
  reply [ "% @@QZ-BEGIN 1"; "invalid command name \"oops\""; "@@QZ-END" ];
  reply [ "% @@QZ-BEGIN 0"; "partial" ];
  reply [ "banner only" ];
  [%expect
    {|
    ((result
      (Error
       ("system-console command failed" (status 1)
        (result "invalid command name \"oops\""))))
     (skipped ()))
    ((result (Error "system-console exited in the middle of a reply"))
     (skipped ()))
    ((result (Error "system-console exited before replying"))
     (skipped ("banner only")))
    |}]
;;
