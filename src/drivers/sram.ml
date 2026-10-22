open! Base
open Hardcaml
open Quartzite

module Chip = struct
  type t =
    { t_aa : float
    ; t_doe : float
    ; t_ba : float
    ; t_oha : float
    ; t_hzoe : float
    ; t_pwe : float
    ; t_aw : float
    ; t_sd : float
    ; t_hd : float
    }
  [@@deriving sexp_of]

  let is61wv102416bll_10 =
    { t_aa = 10.
    ; t_doe = 6.5
    ; t_ba = 6.5
    ; t_oha = 2.5
    ; t_hzoe = 4.
    ; t_pwe = 8.
    ; t_aw = 8.
    ; t_sd = 6.
    ; t_hd = 0.
    }
  ;;
end

let cycles ~clock_hz ns =
  Int.max 1 (Float.iround_up_exn (ns *. Int.to_float clock_hz /. 1e9))
;;

let period_ns ~clock_hz = 1e9 /. Int.to_float clock_hz

(* The I/O budgets. *)
let output_max_ns = 12.
let input_max_ns = 12.
let output_min_ns = 1.

module Make (Config : sig
    val address_bits : int
    val chip : Chip.t
    val pins : Pin.t list
  end) =
struct
  let data_bits = 16
  let capacity_bytes = (1 lsl Config.address_bits) * 2

  module Request = struct
    type 'a t =
      { valid : 'a
      ; write : 'a
      ; address : 'a [@bits Config.address_bits]
      ; writedata : 'a [@bits data_bits]
      ; byteenable : 'a [@bits 2]
      }
    [@@deriving sexp_of, hardcaml]
  end

  module Response = struct
    type 'a t =
      { readdata : 'a [@bits data_bits]
      ; readdatavalid : 'a
      ; ready : 'a
      }
    [@@deriving sexp_of, hardcaml]
  end

  module I = struct
    type 'a t = { dq : 'a [@bits data_bits] [@rtlname "sram_dq_i"] }
    [@@deriving sexp_of, hardcaml]
  end

  module O = struct
    type 'a t =
      { addr : 'a [@bits Config.address_bits] [@rtlname "sram_addr"]
      ; dq : 'a [@bits data_bits] [@rtlname "sram_dq_o"]
      ; dq_oe : 'a [@bits data_bits] [@rtlname "sram_dq_oe"]
      ; ce_n : 'a [@rtlname "sram_ce_n"]
      ; oe_n : 'a [@rtlname "sram_oe_n"]
      ; we_n : 'a [@rtlname "sram_we_n"]
      ; ub_n : 'a [@rtlname "sram_ub_n"]
      ; lb_n : 'a [@rtlname "sram_lb_n"]
      }
    [@@deriving sexp_of, hardcaml]
  end

  (* The ports the pins are on: [O]'s with the three data ports as one. *)
  let () =
    let widths =
      ("sram_dq", data_bits)
      :: List.filter (O.to_list O.port_names_and_widths) ~f:(fun (port, _) ->
        not (String.is_prefix port ~prefix:"sram_dq_"))
    in
    List.iter widths ~f:(fun (port, width) ->
      let pins =
        List.count Config.pins ~f:(fun (pin : Pin.t) -> String.equal pin.port port)
      in
      if pins <> width
      then
        raise_s
          [%message
            "The SRAM pins do not match the ports"
              (port : string)
              (width : int)
              (pins : int)]);
    List.iter Config.pins ~f:(fun (pin : Pin.t) ->
      if not (List.Assoc.mem widths pin.port ~equal:String.equal)
      then raise_s [%message "An SRAM pin is on no port" (pin : Pin.t)])
  ;;

  let pin_groups = [ "sram", Config.pins ]
  let sdc_constraints = []

  let tristate_ports =
    [ { Tristate_wrapper.Port.pad = "sram_dq"
      ; width = data_bits
      ; input = "sram_dq_i"
      ; output = "sram_dq_o"
      ; output_enable = "sram_dq_oe"
      }
    ]
  ;;

  let ports_of names =
    List.filter Config.pins ~f:(fun (pin : Pin.t) ->
      List.mem names pin.port ~equal:String.equal)
    |> Pin.port_patterns
  ;;

  (* [sram_ce_n] is held low, so it has no register and no path. *)
  let output_ports =
    ports_of
      [ "sram_addr"; "sram_dq"; "sram_oe_n"; "sram_we_n"; "sram_ub_n"; "sram_lb_n" ]
  ;;

  let data_ports = ports_of [ "sram_dq" ]

  (* A read's data must reach the capture register by the end of the last OE cycle. From
     OE: out, then tDOE (or tBA), then in. From the address, set a cycle earlier: out,
     then tAA, then in. *)
  let read_cycles ~clock_hz =
    let chip = Config.chip in
    let through ns = output_max_ns +. ns +. input_max_ns in
    Int.max
      (cycles ~clock_hz (through (Float.max chip.t_doe chip.t_ba)))
      (cycles ~clock_hz (through chip.t_aa -. period_ns ~clock_hz))
  ;;

  (* WE stays low long enough for the pulse width, and for the data to be set up at WE's
     rising edge, whatever the skew between the two within the output budgets. The data
     changes with WE's falling edge. *)
  let write_cycles ~clock_hz =
    let chip = Config.chip in
    let skew = output_max_ns -. output_min_ns in
    Int.max
      (cycles ~clock_hz (chip.t_pwe +. skew))
      (cycles ~clock_hz (Float.max chip.t_sd chip.t_aw +. skew))
  ;;

  let constraints () =
    Build_inputs.contribute
      (List.reduce_exn
         ~f:Build_inputs.combine
         (Build_inputs.sdc
            [ Sdc.max_delay ~to_:(Ports output_ports) ~delay_ns:output_max_ns ()
            ; Sdc.min_delay ~to_:(Ports output_ports) ~delay_ns:output_min_ns ()
            ; Sdc.max_delay ~from_:(Ports data_ports) ~delay_ns:input_max_ns ()
            ; Sdc.min_delay ~from_:(Ports data_ports) ~delay_ns:0. ()
            ]
          :: List.concat_map
               [ "FAST_OUTPUT_REGISTER", output_ports
               ; "FAST_OUTPUT_ENABLE_REGISTER", data_ports
               ; "FAST_INPUT_REGISTER", data_ports
               ]
               ~f:(fun (name, ports) ->
                 List.map ports ~f:(fun port ->
                   Build_inputs.instance_assignment ~name ~value:"ON" ~to_:port))))
  ;;

  let create (domain : Domain.t) (request : Signal.t Request.t) ~(dq : Signal.t I.t) =
    let open Signal in
    Request.iter2 request Request.port_widths ~f:(fun signal expected ->
      if width signal <> expected
      then
        raise_s
          [%message
            "An SRAM request has the wrong widths"
              ~request:(Request.map request ~f:width : int Request.t)
              ~expected:(Request.port_widths : int Request.t)]);
    let clock_hz = domain.spec.frequency_hz in
    (* Each pin path is constrained to its budget and each starts or ends at a register
       on this clock, so a budget longer than the period can't be met. *)
    let period_ns = period_ns ~clock_hz in
    if Float.( < ) period_ns (Float.max output_max_ns input_max_ns)
    then
      raise_s
        [%message
          "The SRAM controller's clock is too fast for its I/O budgets"
            (clock_hz : int)
            (period_ns : float)
            (output_max_ns : float)
            (input_max_ns : float)
            ~hint:"run the controller from a clock with a period of at least the budgets"];
    let read_cycles = read_cycles ~clock_hz in
    let write_cycles = write_cycles ~clock_hz in
    constraints ();
    let spec = Domain.reg_spec domain in
    (* Registered pins. OE, WE and the byte lanes are kept active high and inverted at the
       pin. *)
    let addr = Always.Variable.reg spec ~width:Config.address_bits in
    let dq_out = Always.Variable.reg spec ~width:data_bits in
    let dq_oe = Always.Variable.reg spec ~width:data_bits in
    let oe = Always.Variable.reg spec ~width:1 in
    let we = Always.Variable.reg spec ~width:1 in
    let lanes = Always.Variable.reg spec ~width:2 in
    let count =
      Always.Variable.reg
        spec
        ~width:(num_bits_to_represent (Int.max read_cycles write_cycles))
    in
    let writing = Always.Variable.reg spec ~width:1 in
    let issue_read = Always.Variable.wire ~default:gnd in
    let module State = struct
      type t =
        | Idle
        | Setup
        | Read
        | Write
        | Hold
      [@@deriving sexp_of, compare, enumerate]
    end
    in
    let state = Always.State_machine.create (module State) spec in
    let open Always in
    compile
      [ state.switch
          [ ( Idle
            , [ oe <-- gnd
              ; we <-- gnd
              ; lanes <--. 0
              ; dq_oe <--. 0
              ; when_
                  request.valid
                  [ (* The first cycle of an access drives nothing. *)
                    addr <-- request.address
                  ; dq_out <-- request.writedata
                  ; writing <-- request.write
                  ; lanes <-- mux2 request.write request.byteenable (ones 2)
                  ; state.set_next Setup
                  ]
              ] )
          ; ( Setup
            , [ count <--. 1
              ; if_
                  writing.value
                  [ we <-- vdd; dq_oe <-- ones data_bits; state.set_next Write ]
                  [ oe <-- vdd; state.set_next Read ]
              ] )
          ; ( Read
            , [ count <-- count.value +:. 1
              ; when_
                  (count.value ==:. read_cycles)
                  [ issue_read <-- vdd; oe <-- gnd; lanes <--. 0; state.set_next Idle ]
              ] )
          ; ( Write
            , [ count <-- count.value +:. 1
              ; when_ (count.value ==:. write_cycles) [ we <-- gnd; state.set_next Hold ]
              ] )
          ; Hold, [ dq_oe <--. 0; lanes <--. 0; state.set_next Idle ]
          ]
      ];
    (* The register has no clear, so it fits in the data pins' I/O cells. The data is captured
       on the clock edge that ends the last OE cycle. *)
    let captured = reg (Reg_spec.create () ~clock:domain.clock) dq.dq in
    let readdatavalid = reg spec issue_read.value in
    ( { Response.readdata = captured; readdatavalid; ready = state.is Idle }
    , { O.addr = addr.value
      ; dq = dq_out.value
      ; dq_oe = dq_oe.value
      ; ce_n = gnd
      ; oe_n = ~:(oe.value)
      ; we_n = ~:(we.value)
      ; ub_n = ~:(msb lanes.value)
      ; lb_n = ~:(lsb lanes.value)
      } )
  ;;

  module Model = struct
    type t =
      { clock_hz : int
      ; chip : Chip.t
      ; memory : (int, int) Hashtbl.t
      ; mutable last_address : int
      ; mutable address_steady : int (* cycles the address has held *)
      ; mutable last_data : int
      ; mutable data_steady : int (* cycles [o.dq] has held *)
      ; mutable released : int (* the last cycle the chip stopped driving the data pins *)
      ; mutable oe_low : int
      ; mutable we_low : int
      ; mutable write_address : int
      ; mutable write_data : int
      ; mutable write_lanes : int
      ; mutable write_address_steady : int (* as of the last cycle WE was low *)
      ; mutable write_data_steady : int
      ; mutable read_counted : bool (* this read's word has been counted *)
      ; mutable cycle : int
      ; mutable reads : int
      ; mutable writes : int
      ; mutable last_driven : int
      }

    let create ?(chip = Config.chip) ~clock_hz () =
      { clock_hz
      ; chip
      ; memory = Hashtbl.create (module Int)
      ; last_address = -1
      ; address_steady = 0
      ; last_data = -1
      ; data_steady = 0
      ; released = Int.min_value / 2
      ; oe_low = 0
      ; we_low = 0
      ; write_address = 0
      ; write_data = 0
      ; write_lanes = 0
      ; write_address_steady = 0
      ; write_data_steady = 0
      ; read_counted = false
      ; cycle = 0
      ; reads = 0
      ; writes = 0
      ; last_driven = 0
      }
    ;;

    let reads t = t.reads
    let writes t = t.writes
    let unwritten address = address * 0x9E37 lxor (address lsr 5) land 0xffff

    let model t (o : Bits.t ref O.t) (i : Bits.t ref I.t) =
      let chip = t.chip in
      let cycles ns = cycles ~clock_hz:t.clock_hz ns in
      let now = t.cycle in
      t.cycle <- t.cycle + 1;
      let fail rule details =
        raise_s
          [%message
            "The SRAM model saw the pins do what the chip does not allow"
              (rule : string)
              ~cycle:(now : int)
              (details : Sexp.t)]
      in
      let bit field = Bits.to_bool !field in
      let selected = not (bit o.ce_n) in
      let address = Bits.to_int !(o.addr) in
      if address = t.last_address
      then t.address_steady <- t.address_steady + 1
      else (
        t.address_steady <- 1;
        t.last_address <- address);
      let data = Bits.to_int !(o.dq) in
      if data = t.last_data
      then t.data_steady <- t.data_steady + 1
      else (
        t.data_steady <- 1;
        t.last_data <- data);
      (* One bit set per selected byte lane. *)
      let lanes = (if bit o.lb_n then 0 else 0b01) lor if bit o.ub_n then 0 else 0b10 in
      let fpga_drives = Bits.to_int !(o.dq_oe) <> 0 in
      let reading = selected && (not (bit o.oe_n)) && bit o.we_n && lanes <> 0 in
      let writing = selected && (not (bit o.we_n)) && lanes <> 0 in
      if reading && fpga_drives
      then fail "the chip and the FPGA both drive the data pins" [%message ""];
      if t.oe_low > 0 && not reading then t.released <- now;
      (* The chip's outputs take up to tHZOE to release after OE rises, so must
         not drive within that time. *)
      if (not reading) && fpga_drives && now - t.released < cycles chip.t_hzoe
      then
        fail
          "the FPGA drove the data pins within tHZOE of OE rising"
          [%message "" ~cycles:(now - t.released : int) ~needs:(cycles chip.t_hzoe : int)];
      (* Writes: the chip takes the word when WE rises. *)
      if writing
      then (
        if t.we_low > 0 && address <> t.write_address
        then fail "the address changed while WE was low" [%message ""];
        if Bits.to_int !(o.dq_oe) <> 0xffff
        then fail "WE low without the FPGA driving every data pin" [%message ""];
        if t.we_low > 0 && (data <> t.write_data || lanes <> t.write_lanes)
        then fail "the data or the byte lanes changed while WE was low" [%message ""];
        t.we_low <- t.we_low + 1;
        t.write_address <- address;
        t.write_data <- data;
        t.write_lanes <- lanes;
        t.write_address_steady <- t.address_steady;
        t.write_data_steady <- t.data_steady)
      else if t.we_low > 0
      then (
        if t.we_low < cycles chip.t_pwe
        then
          fail
            "WE low for less than tWE"
            [%message "" ~cycles:(t.we_low : int) ~needs:(cycles chip.t_pwe : int)];
        (* Setup to the end of the write which is WE rising. *)
        if t.write_address_steady < cycles chip.t_aw
        then
          fail
            "the address was set up for less than tAW before WE rose"
            [%message
              "" ~cycles:(t.write_address_steady : int) ~needs:(cycles chip.t_aw : int)];
        if t.write_data_steady < cycles chip.t_sd
        then
          fail
            "the data was set up for less than tSD before WE rose"
            [%message
              "" ~cycles:(t.write_data_steady : int) ~needs:(cycles chip.t_sd : int)];
        let old =
          Hashtbl.find t.memory t.write_address
          |> Option.value ~default:(unwritten t.write_address)
        in
        let keep =
          (if t.write_lanes land 1 = 0 then 0x00ff else 0)
          lor if t.write_lanes land 2 = 0 then 0xff00 else 0
        in
        Hashtbl.set
          t.memory
          ~key:t.write_address
          ~data:(old land keep lor (t.write_data land lnot keep land 0xffff));
        t.writes <- t.writes + 1;
        t.we_low <- 0);
      (* Reads: the word once the address and OE have been steady long enough. *)
      t.oe_low <- (if reading then t.oe_low + 1 else 0);
      if (not reading) || t.address_steady = 1 then t.read_counted <- false;
      if reading
      then (
        let ready =
          t.address_steady >= cycles chip.t_aa && t.oe_low >= cycles chip.t_doe
        in
        let word =
          if ready
          then Hashtbl.find t.memory address |> Option.value ~default:(unwritten address)
          else lnot (unwritten address) land 0xffff
        in
        if ready && not t.read_counted
        then (
          t.reads <- t.reads + 1;
          t.read_counted <- true);
        t.last_driven <- word;
        i.dq := Bits.of_int ~width:data_bits word)
      else
        (* The chip drives nothing. The pins carry the complement of the last word driven,
           so a capture after OE has risen reads a wrong value. *)
        i.dq := Bits.of_int ~width:data_bits (lnot t.last_driven land 0xffff)
    ;;
  end
end
