open! Core
open Hardcaml

(* The speed grade is the last digit of an ordering code, e.g., 7 in 10M50DAF484C7G and in
   EP4CE115F29C7. *)
let speed_grade device =
  match String.rfindi device ~f:(fun _ c -> Char.is_digit c) with
  | Some i -> String.of_char device.[i]
  | None ->
    raise_s
      [%message
        "Cannot read a speed grade from this device name"
          (device : string)
          ~hint:"pass the full ordering code, e.g., 10M50DAF484C7G"]
;;

module Ports = struct
  module I = struct
    type 'a t =
      { clk_clk : 'a
      ; reset_reset_n : 'a
      ; master_readdata : 'a [@bits 32]
      ; master_waitrequest : 'a
      ; master_readdatavalid : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { master_address : 'a [@bits 32]
      ; master_read : 'a
      ; master_write : 'a
      ; master_writedata : 'a [@bits 32]
      ; master_byteenable : 'a [@bits 4]
      ; master_reset_reset : 'a
      }
    [@@deriving hardcaml]
  end
end

let entity = "jtag_bridge"

(* Saved by qsys-script from a system holding a clock source and an
   altera_jtag_avalon_master, with the master's Avalon-MM port, its reset request, and the
   clock and reset inputs exported. The system gets its name from the file name. *)
let qsys ~family ~device ~clock_hz =
  let family = Family.to_string family in
  let speed_grade = speed_grade device in
  [%string
    {|<?xml version="1.0" encoding="UTF-8"?>
<system name="$${FILENAME}">
 <component name="$${FILENAME}" displayName="$${FILENAME}" version="1.0" description="" tags="" categories="" />
 <parameter name="clockCrossingAdapter" value="HANDSHAKE" />
 <parameter name="device" value="%{device}" />
 <parameter name="deviceFamily" value="%{family}" />
 <parameter name="deviceSpeedGrade" value="%{speed_grade}" />
 <parameter name="fabricMode" value="QSYS" />
 <parameter name="generateLegacySim" value="false" />
 <parameter name="generationId" value="0" />
 <parameter name="globalResetBus" value="false" />
 <parameter name="hdlLanguage" value="VERILOG" />
 <parameter name="hideFromIPCatalog" value="false" />
 <parameter name="lockedInterfaceDefinition" value="" />
 <parameter name="maxAdditionalLatency" value="1" />
 <parameter name="projectName" value="" />
 <parameter name="sopcBorderPoints" value="false" />
 <parameter name="systemHash" value="0" />
 <parameter name="testBenchDutName" value="" />
 <parameter name="timeStamp" value="0" />
 <parameter name="useTestBenchNamingPattern" value="false" />
 <instanceScript></instanceScript>
 <interface name="clk" internal="clk.clk_in" type="clock" dir="end" />
 <interface name="master" internal="master.master" type="avalon" dir="start" />
 <interface name="master_reset" internal="master.master_reset" type="reset" dir="start" />
 <interface name="reset" internal="clk.clk_in_reset" type="reset" dir="end" />
 <module name="clk" kind="clock_source" version="18.1" enabled="1">
  <parameter name="clockFrequency" value="%{clock_hz#Int}" />
  <parameter name="clockFrequencyKnown" value="true" />
  <parameter name="inputClockFrequency" value="0" />
  <parameter name="resetSynchronousEdges" value="DEASSERT" />
 </module>
 <module name="master" kind="altera_jtag_avalon_master" version="18.1" enabled="1">
  <parameter name="AUTO_DEVICE" value="%{device}" />
  <parameter name="AUTO_DEVICE_FAMILY" value="%{family}" />
  <parameter name="AUTO_DEVICE_SPEEDGRADE" value="%{speed_grade}" />
  <parameter name="COMPONENT_CLOCK" value="0" />
  <parameter name="FAST_VER" value="0" />
  <parameter name="FIFO_DEPTHS" value="2" />
  <parameter name="PLI_PORT" value="50000" />
  <parameter name="USE_PLI" value="0" />
 </module>
 <connection kind="clock" version="18.1" start="clk.clk" end="master.clk" />
 <connection kind="reset" version="18.1" start="clk.clk_reset" end="master.clk_reset" />
 <interconnectRequirement for="$system" name="qsys_mm.clockCrossingAdapter" value="HANDSHAKE" />
 <interconnectRequirement for="$system" name="qsys_mm.enableEccProtection" value="FALSE" />
 <interconnectRequirement for="$system" name="qsys_mm.insertDefaultSlave" value="FALSE" />
 <interconnectRequirement for="$system" name="qsys_mm.maxAdditionalLatency" value="1" />
</system>
|}]
;;

(* The SLD node in the master brings the device's JTAG pins into the timing analysis which
   reports them unconstrained. The pins connect to the dedicated JTAG block so timing to
   them is set by the cable and the TCK rate the JTAG server picks. *)
let jtag_pin_constraints =
  [ Sdc.false_path ~from_:(Ports [ "altera_reserved_tdi"; "altera_reserved_tms" ]) ()
  ; Sdc.false_path ~to_:(Ports [ "altera_reserved_tdo" ]) ()
  ]
;;

module Hardware (Bus : Avalon.Mm) = struct
  let entity = entity
  let qsys = qsys

  let create ?(instance = "jtag_master") scope ~family ~device (domain : Domain.t) ~slave =
    let open Signal in
    if Bus.Spec.data_bits <> 32
    then
      raise_s
        [%message
          "The JTAG master's data is 32 bits wide"
            ~data_bits:(Bus.Spec.data_bits : int)
            ~hint:"build the bus with data_bits = 32"];
    let module Instance = External_rtl.Make (struct
        let entity = entity

        let sources =
          [ External_rtl.Source.generated
              ~name:(entity ^ ".qsys")
              ~contents:(qsys ~family ~device ~clock_hz:domain.spec.frequency_hz)
          ]
        ;;

        module I = Ports.I
        module O = Ports.O
      end)
    in
    Build_inputs.contribute (Build_inputs.sdc jtag_pin_constraints);
    let s2m = Bus.Slave_to_master.Of_signal.wires () in
    let o =
      Instance.create
        ~instance
        ~simulation_model:(fun _ ->
          { Ports.O.master_address = zero 32
          ; master_read = gnd
          ; master_write = gnd
          ; master_writedata = zero 32
          ; master_byteenable = zero 4
          ; master_reset_reset = gnd
          })
        scope
        { Ports.I.clk_clk = domain.clock
        ; reset_reset_n = ~:(domain.clear)
        ; master_readdata = s2m.readdata
        ; master_waitrequest = s2m.waitrequest
        ; master_readdatavalid = s2m.readdatavalid
        }
    in
    let address_bits = Bus.Spec.address_bits in
    let m2s =
      { Bus.Master_to_slave.address =
          uresize o.master_address.:[Int.min 31 (address_bits + 1), 2] address_bits
      ; read = o.master_read
      ; write = o.master_write
      ; writedata = o.master_writedata
      ; byteenable = o.master_byteenable
      ; burstcount = one Bus.Spec.burst_bits
      }
    in
    let slave_s2m, result = slave m2s in
    Bus.Slave_to_master.Of_signal.assign s2m slave_s2m;
    result, o.master_reset_reset
  ;;
end

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "objects assigned and never read in the generated JTAG master \
           (jtag_bridge_master_timing_adt.sv and jtag_bridge_master_b2p_adapter.sv)"
    ; Message_policy.allow
        10230
        ~because:"a truncated assignment in jtag_bridge_master_b2p_adapter.sv"
    ; Message_policy.allow
        12241
        ~because:"connectivity warnings on ports the generated JTAG master leaves unused"
    ]
;;

(* Host side *)

type t =
  { console : System_console.t
  ; service_path : string
  }

let service_path t = t.service_path

let select_service_path paths ~cable =
  let candidates =
    match cable with
    | None -> paths
    | Some cable -> List.filter paths ~f:(String.is_substring ~substring:cable)
  in
  match candidates with
  | [ path ] -> Ok path
  | [] ->
    Or_error.error_s
      [%message
        "No JTAG master found"
          (cable : string option)
          ~found:(paths : string list)
          ~hint:
            "program the board with a design that instantiates Jtag_master.Hardware, and \
             check the board is powered"]
  | several ->
    Or_error.error_s
      [%message
        "Several JTAG masters found"
          ~found:(several : string list)
          ~hint:"pass ~cable with a part of the service path that picks one, e.g., USB-0"]
;;

(* system-console returns a TCL list. A path holding spaces is braced. *)
let split_tcl_list s =
  let rec go chars current acc ~depth =
    match chars with
    | [] ->
      let acc =
        if List.is_empty current then acc else String.of_list (List.rev current) :: acc
      in
      List.rev acc
    | '{' :: rest when depth = 0 -> go rest current acc ~depth:1
    | '}' :: rest when depth = 1 -> go rest current acc ~depth:0
    | (' ' | '\n' | '\t') :: rest when depth = 0 ->
      let acc =
        if List.is_empty current then acc else String.of_list (List.rev current) :: acc
      in
      go rest [] acc ~depth
    | c :: rest -> go rest (c :: current) acc ~depth
  in
  go (String.to_list s) [] [] ~depth:0
;;

let tcl_brace s = "{" ^ s ^ "}"

let connect ?on_output toolchain ?cable () =
  let open Or_error.Let_syntax in
  let%bind console = System_console.start ?on_output toolchain in
  let result =
    let%bind paths = System_console.eval console "get_service_paths master" in
    let%bind service_path = select_service_path (split_tcl_list paths) ~cable in
    let%map (_ : string) =
      System_console.eval console ("open_service master " ^ tcl_brace service_path)
    in
    { console; service_path }
  in
  if Result.is_error result then System_console.close console;
  result
;;

let close t =
  (match
     System_console.eval t.console ("close_service master " ^ tcl_brace t.service_path)
   with
   | Ok (_ : string) | Error _ -> ());
  System_console.close t.console
;;

let check_aligned address =
  if address < 0 || address % 4 <> 0
  then
    Or_error.error_s
      [%message
        "A JTAG master address must be a non-negative multiple of 4" (address : int)]
  else Ok ()
;;

let parse_words reply =
  String.split_on_chars reply ~on:[ ' '; '\n'; '\t' ]
  |> List.filter ~f:(Fn.non String.is_empty)
  |> List.map ~f:(fun word ->
    match Int.of_string word with
    | value -> Ok value
    | exception _ ->
      Or_error.error_s [%message "Not a word in a master_read_32 reply" (word : string)])
  |> Or_error.all
  |> Or_error.map ~f:Array.of_list
;;

let master t command arguments =
  System_console.eval
    t.console
    (String.concat ~sep:" " (command :: tcl_brace t.service_path :: arguments))
;;

let hex value = sprintf "0x%08x" (value land 0xFFFF_FFFF)

let read_memory t ~address ~words =
  let open Or_error.Let_syntax in
  let%bind () = check_aligned address in
  let%bind reply = master t "master_read_32" [ hex address; Int.to_string words ] in
  let%bind values = parse_words reply in
  if Array.length values = words
  then Ok values
  else
    Or_error.error_s
      [%message
        "master_read_32 returned the wrong number of words"
          ~expected:(words : int)
          ~returned:(Array.length values : int)]
;;

let write_memory t ~address values =
  let open Or_error.Let_syntax in
  let%bind () = check_aligned address in
  let list = Array.to_list values |> List.map ~f:hex |> String.concat ~sep:" " in
  let%map (_ : string) =
    master t "master_write_32" [ hex address; "[list " ^ list ^ "]" ]
  in
  ()
;;

let read32 t ~address =
  Or_error.map (read_memory t ~address ~words:1) ~f:(fun words -> words.(0))
;;

let write32 t ~address value = write_memory t ~address [| value |]

let register_address ?(base = 0) registers name =
  base + (4 * Avalon.Register_file.address registers name)
;;

let find_register registers name =
  match
    List.find registers ~f:(fun (r : _ Avalon.Register_file.spec) ->
      String.equal r.name name)
  with
  | Some r -> Ok r
  | None ->
    Or_error.error_s
      [%message
        "No register has this name"
          (name : string)
          ~registers:
            (List.map registers ~f:(fun (r : _ Avalon.Register_file.spec) -> r.name)
             : string list)]
;;

let read_register ?base t registers name =
  let open Or_error.Let_syntax in
  let%bind register = find_register registers name in
  match register.access with
  | `Write_only ->
    Or_error.error_s
      [%message "This register is write-only and reads as 0" (name : string)]
  | `Read_only _ | `Read_write _ ->
    let%map word = read32 t ~address:(register_address ?base registers name) in
    Bits.of_int ~width:register.width word
;;

let write_register ?base t registers name value =
  let open Or_error.Let_syntax in
  let%bind register = find_register registers name in
  match register.access with
  | `Read_only _ ->
    Or_error.error_s [%message "This register is read-only" (name : string)]
  | `Read_write _ | `Write_only ->
    if Bits.width value <> register.width
    then
      Or_error.error_s
        [%message
          "The value's width differs from the register's"
            (name : string)
            ~register_width:(register.width : int)
            ~value_width:(Bits.width value : int)]
    else write32 t ~address:(register_address ?base registers name) (Bits.to_int value)
;;
