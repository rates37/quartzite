open! Base

(* Register addresses and bits. From the datasheet (rev. G, register map). *)
let devid = 0x00
let bw_rate = 0x2C
let power_ctl = 0x2D
let int_enable = 0x2E
let int_map = 0x2F
let int_source = 0x30
let data_format = 0x31
let datax0 = 0x32
let measure = 0x08
let data_ready = 0x80

let read_only address =
  address = devid
  || (address >= 0x01 && address <= 0x1C)
  || address = int_source
  || (address >= datax0 && address <= 0x39)
;;

(* The shortest SCLK period, and the shortest time CS stays high between transactions, in
   nanoseconds. *)
let sclk_min_period_ns = 200.
let cs_disable_ns = 150.

module Transaction = struct
  type t =
    | Write of
        { address : int
        ; data : int list
        }
    | Read of
        { address : int
        ; data : int list
        }
  [@@deriving sexp_of]
end

type t =
  { clock_hz : int
  ; registers : int array
  ; mutable acceleration : float * float * float
  ; mutable cycle : int
  ; mutable next_sample : int option
  ; mutable samples : int
  ; mutable last_cs_n : bool
  ; mutable last_sclk : bool
  ; mutable since_sclk_edge : int
  ; mutable since_cs_rise : int
  ; mutable selected : bool
  ; mutable bits : int (* received in this transaction *)
  ; mutable shift_in : int
  ; mutable command : int option
  ; mutable bytes : int list (* data bytes, ordered newest first *)
  ; mutable shift_out : int
  ; mutable sdo : bool
  ; mutable read_data : bool (* a data register was read in this transaction *)
  ; mutable transactions : Transaction.t list (* newest first *)
  }

let create ~clock_hz () =
  let registers = Array.create ~len:64 0 in
  registers.(devid) <- 0xE5;
  registers.(bw_rate) <- 0x0A;
  registers.(int_source) <- 0x02;
  { clock_hz
  ; registers
  ; acceleration = 0., 0., 0.
  ; cycle = 0
  ; next_sample = None
  ; samples = 0
  ; last_cs_n = true
  ; last_sclk = true
  ; since_sclk_edge = 0
  ; since_cs_rise = Int.max_value / 2
  ; selected = false
  ; bits = 0
  ; shift_in = 0
  ; command = None
  ; bytes = []
  ; shift_out = 0
  ; sdo = false
  ; read_data = false
  ; transactions = []
  }
;;

let set_acceleration t ~x ~y ~z = t.acceleration <- x, y, z
let sdo t = t.sdo
let register t address = t.registers.(address)
let samples t = t.samples
let transactions t = List.rev t.transactions
let ns_of_cycles t cycles = Float.of_int cycles *. 1e9 /. Float.of_int t.clock_hz

let fail t rule =
  raise_s
    [%message
      "The ADXL345 model saw the pins do what the chip does not allow"
        (rule : string)
        ~cycle:(t.cycle : int)]
;;

let interrupts t =
  let active = t.registers.(int_source) land t.registers.(int_enable) in
  let map = t.registers.(int_map) in
  let invert = t.registers.(data_format) land 0x20 <> 0 in
  let level pending = Bool.( <> ) (pending <> 0) invert in
  level (active land lnot map), level (active land map)
;;

let int1 t = fst (interrupts t)
let int2 t = snd (interrupts t)

(* 3200 Hz at code 0xF, halving with each step down. *)
let rate_hz t = 3200. /. (2. **. Float.of_int (15 - (t.registers.(bw_rate) land 0xF)))
let measuring t = t.registers.(power_ctl) land measure <> 0

(* The counts for [g]. In full resolution, 3.9 mg per count, with 10 bits at 2 g and one
   more bit for each range above. Otherwise 10 bits at every range. Right justified and sign
   extended to 16 bits, as the chip returns them. *)
let counts t g =
  let format = t.registers.(data_format) in
  if format land 0x04 <> 0 then fail t "the model does not support left-justified data";
  let range = format land 0x3 in
  let full_resolution = format land 0x08 <> 0 in
  let bits = if full_resolution then 10 + range else 10 in
  let g_per_count =
    if full_resolution then 1. /. 256. else Float.of_int (4 lsl range) /. 1024.
  in
  let limit = 1 lsl (bits - 1) in
  let count = Float.iround_nearest_exn (g /. g_per_count) in
  Int.clamp_exn count ~min:(-limit) ~max:(limit - 1) land 0xFFFF
;;

let sample t =
  let x, y, z = t.acceleration in
  List.iteri [ x; y; z ] ~f:(fun axis g ->
    let value = counts t g in
    t.registers.(datax0 + (2 * axis)) <- value land 0xFF;
    t.registers.(datax0 + (2 * axis) + 1) <- value lsr 8);
  t.registers.(int_source) <- t.registers.(int_source) lor data_ready;
  t.samples <- t.samples + 1
;;

let sample_period t = Float.iround_nearest_exn (Float.of_int t.clock_hz /. rate_hz t)

let write_register t address value =
  if read_only address
  then fail t (Printf.sprintf "a write to read-only register 0x%02X" address);
  let was_measuring = measuring t in
  t.registers.(address) <- value;
  if (not was_measuring) && measuring t
  then t.next_sample <- Some (t.cycle + sample_period t)
  else if not (measuring t)
  then t.next_sample <- None
;;

let command_address command = command land 0x3F
let command_reads command = command land 0x80 <> 0
let command_multi command = command land 0x40 <> 0

(* The register a data byte is at: the next address for each byte with the multi-byte
   bit. *)
let byte_address t command =
  let index = List.length t.bytes in
  if index > 0 && not (command_multi command)
  then fail t "more than one data byte without the multi-byte bit";
  command_address command + index
;;

let start t =
  if Float.( < ) (ns_of_cycles t t.since_cs_rise) cs_disable_ns
  then fail t "CS high for less than 150 ns between transactions";
  t.selected <- true;
  t.bits <- 0;
  t.command <- None;
  t.bytes <- [];
  t.read_data <- false
;;

let finish t =
  t.selected <- false;
  t.sdo <- false;
  t.since_cs_rise <- 0;
  if t.bits % 8 <> 0 then fail t "CS rose part way through a byte";
  Option.iter t.command ~f:(fun command ->
    let address = command_address command in
    let data = List.rev t.bytes in
    t.transactions
    <- (if command_reads command
        then Transaction.Read { address; data }
        else Transaction.Write { address; data })
       :: t.transactions);
  (* Reading the data clears DATA_READY. *)
  if t.read_data
  then t.registers.(int_source) <- t.registers.(int_source) land lnot data_ready
;;

let rising t ~sdi =
  t.shift_in <- Int.bit_and (Int.bit_or (t.shift_in lsl 1) (Bool.to_int sdi)) 0xFF;
  t.bits <- t.bits + 1;
  if t.bits % 8 = 0
  then (
    match t.command with
    | None -> t.command <- Some t.shift_in
    | Some command ->
      if command_reads command
      then t.bytes <- t.shift_out :: t.bytes
      else (
        let address = byte_address t command in
        write_register t address t.shift_in;
        t.bytes <- t.shift_in :: t.bytes))
;;

(* The chip shifts its data out on the falling edge. *)
let falling t =
  match t.command with
  | Some command when command_reads command ->
    if t.bits % 8 = 0
    then (
      let address = byte_address t command in
      if address >= datax0 && address <= datax0 + 5 then t.read_data <- true;
      t.shift_out <- t.registers.(address));
    t.sdo <- (t.shift_out lsr (7 - (t.bits % 8))) land 1 = 1
  | _ -> ()
;;

let step t ~cs_n ~sclk ~sdi =
  let cs_changed = Bool.( <> ) cs_n t.last_cs_n in
  let sclk_changed = Bool.( <> ) sclk t.last_sclk in
  if cs_changed && not sclk
  then fail t "CS changed with SCLK low; the chip runs SPI mode 3, with SCLK idle high";
  if cs_changed && sclk_changed then fail t "CS and SCLK changed in the same cycle";
  if cs_changed then if cs_n then finish t else start t;
  if sclk_changed && t.selected
  then (
    if Float.( < ) (ns_of_cycles t t.since_sclk_edge) (sclk_min_period_ns /. 2.)
    then fail t "SCLK faster than 5 MHz";
    if sclk then rising t ~sdi else falling t);
  t.since_sclk_edge <- (if sclk_changed then 1 else t.since_sclk_edge + 1);
  if cs_n then t.since_cs_rise <- t.since_cs_rise + 1;
  (match t.next_sample with
   | Some at when t.cycle >= at ->
     sample t;
     t.next_sample <- Some (at + sample_period t)
   | _ -> ());
  t.last_cs_n <- cs_n;
  t.last_sclk <- sclk;
  t.cycle <- t.cycle + 1
;;
