open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Memory = Board.Memory

module Cyclone_iv_e = Quartzite.Memory.Make (struct
    let family = Family.Cyclone_iv_e
    let part = "EP4CE115"
    let jtag_idcode = 0x020F70DD
    let block_ram = Block_ram.M9k
    let block_ram_blocks = 432
    let memory_primitive = "altsyncram"
    let capacity = Capacity.none
    let memory_initialisation_assignments = []

    module Pll = Quartzite.Pll.Make (struct
        let family = Family.Cyclone_iv_e

        module Attribute = Quartzite_cyclone4.Attribute
      end)

    module Attribute = Quartzite_cyclone4.Attribute

    let configuration_image = `Jic "EPCS64"
    let pin_banks = None
    let on_die_adc = None
    let user_flash = None
  end)

(* A Cyclone V part, for the M10K rows. No supported board here has one.
   The PLL and attribute modules only complete the signature, and nothing
   below uses them. *)
module Cyclone_v = Quartzite.Memory.Make (struct
    let family = Family.Cyclone_v
    let part = "5CSEMA5"
    let jtag_idcode = 0x02D020DD
    let block_ram = Block_ram.M10k
    let block_ram_blocks = 397
    let memory_primitive = "altsyncram"
    let capacity = Capacity.none
    let memory_initialisation_assignments = []

    module Pll = Quartzite.Pll.Make (struct
        let family = Family.Cyclone_v

        module Attribute = Quartzite_cyclone4.Attribute
      end)

    module Attribute = Quartzite_cyclone4.Attribute

    let configuration_image = `Jic "EPCS64"
    let pin_banks = None
    let on_die_adc = None
    let user_flash = None
  end)

let%expect_test "the block RAM the DE10-Lite's part has" =
  printf
    "%d M9K blocks, %d bits, %d Kbit\n"
    De10_lite.Device.block_ram_blocks
    Memory.block_ram_bits
    (Memory.block_ram_bits / 1024);
  [%expect {| 182 M9K blocks, 1677312 bits, 1638 Kbit |}]
;;

let%expect_test "how many blocks a shape costs" =
  let show ~width ~depth =
    printf "%3d x %-6d %3d blocks\n" width depth (Memory.blocks_used ~width ~depth)
  in
  show ~width:1 ~depth:8192;
  show ~width:9 ~depth:1024;
  show ~width:36 ~depth:256;
  show ~width:8 ~depth:4096;
  show ~width:72 ~depth:256;
  show ~width:12 ~depth:512;
  [%expect
    {|
     1 x 8192     1 blocks
     9 x 1024     1 blocks
    36 x 256      1 blocks
     8 x 4096     4 blocks
    72 x 256      2 blocks
    12 x 512      1 blocks
    |}]
;;

(* The fitter spends 9 blocks on 9 by 8192, one more than this lower bound. *)
let%expect_test "how many M10K blocks a shape costs" =
  let show ~width ~depth =
    printf "%3d x %-6d %3d blocks\n" width depth (Cyclone_v.blocks_used ~width ~depth)
  in
  show ~width:5 ~depth:2048;
  show ~width:4 ~depth:2048;
  show ~width:10 ~depth:1024;
  show ~width:12 ~depth:4096;
  show ~width:1 ~depth:65536;
  show ~width:36 ~depth:256;
  show ~width:72 ~depth:256;
  show ~width:40 ~depth:1024;
  show ~width:9 ~depth:8192;
  [%expect
    {|
     5 x 2048     1 blocks
     4 x 2048     1 blocks
    10 x 1024     1 blocks
    12 x 4096     6 blocks
     1 x 65536    8 blocks
    36 x 256      1 blocks
    72 x 256      2 blocks
    40 x 1024     4 blocks
     9 x 8192     8 blocks
    |}]
;;

let parts =
  [ "10M50 (DE10-Lite)", Memory.check_fits
  ; "EP4CE115 (DE2-115)", Cyclone_iv_e.check_fits
  ]
;;

let show_fit ~width ~depth (name, check) =
  printf "%s: " name;
  match check ~width ~depth with
  | Ok () -> printf "fits\n"
  | Error error -> print_s [%sexp (error : Error.t)]
;;

let%expect_test "a memory one part holds and the other does not" =
  List.iter parts ~f:(show_fit ~width:8 ~depth:262_144);
  [%expect
    {|
    10M50 (DE10-Lite): ("The memory is larger than the block RAM on this device" (device 10M50)
     (family "MAX 10") (width 8) (depth 262144) (requested_bits 2097152)
     (available_bits 1677312) (blocks_needed 256) (blocks_available 182)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
    EP4CE115 (DE2-115): fits
    |}]
;;

let%expect_test "a VGA framebuffer fits neither part" =
  List.iter parts ~f:(show_fit ~width:12 ~depth:(640 * 480));
  [%expect
    {|
    10M50 (DE10-Lite): ("The memory is larger than the block RAM on this device" (device 10M50)
     (family "MAX 10") (width 12) (depth 307200) (requested_bits 3686400)
     (available_bits 1677312) (blocks_needed 450) (blocks_available 182)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
    EP4CE115 (DE2-115): ("The memory is larger than the block RAM on this device" (device EP4CE115)
     (family "Cyclone IV E") (width 12) (depth 307200) (requested_bits 3686400)
     (available_bits 3981312) (blocks_needed 450) (blocks_available 432)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
    |}]
;;

let%expect_test "a quarter of that frame fits both" =
  List.iter parts ~f:(show_fit ~width:12 ~depth:(320 * 240));
  [%expect
    {|
    10M50 (DE10-Lite): fits
    EP4CE115 (DE2-115): fits
    |}]
;;

let show_raise f =
  match f () with
  | (_ : Signal.t) -> print_endline "did not raise"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

let%expect_test "a memory too big for the part raises where it is built" =
  let clock = input "clock" 1 in
  show_raise (fun () ->
    Memory.single_port
      ~clock
      ~address:(input "address" 19)
      ~write_enable:(input "we" 1)
      ~write_data:(input "d" 12)
      ~depth:(640 * 480)
      ());
  [%expect
    {|
    ("The memory is larger than the block RAM on this device" (device 10M50)
     (family "MAX 10") (width 12) (depth 307200) (requested_bits 3686400)
     (available_bits 1677312) (blocks_needed 450) (blocks_available 182)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
    |}]
;;

let%expect_test "the same memory built out of logic is not checked against the block RAM" =
  let clock = input "clock" 1 in
  show_raise (fun () ->
    Memory.single_port
      ~style:`Logic
      ~clock
      ~address:(input "address" 19)
      ~write_enable:(input "we" 1)
      ~write_data:(input "d" 12)
      ~depth:(640 * 480)
      ());
  [%expect {| did not raise |}]
;;

let%expect_test "an address that cannot reach every word raises, naming the width wanted" =
  let clock = input "clock" 1 in
  show_raise (fun () ->
    Memory.single_port
      ~clock
      ~address:(input "address" 8)
      ~write_enable:(input "we" 1)
      ~write_data:(input "d" 8)
      ~depth:1024
      ());
  [%expect
    {|
    ("A memory address is the wrong width for its depth" (which single_port)
     (depth 1024) (address_width 8) (expected 10)
     (hint "use [Signal.address_bits_for depth]"))
    |}]
;;

let declaration circuit =
  let buffer = Buffer.create 4096 in
  Rtl.output ~output_mode:(To_buffer buffer) Verilog circuit;
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    List.exists [ "ramstyle"; "store["; "always" ] ~f:(fun fragment ->
      String.is_substring line ~substring:fragment))
  |> List.iter ~f:(fun line -> print_endline (String.strip line))
;;

let store ?style ?read_address ~clock () =
  let address = input "address" 10 in
  match read_address with
  | None ->
    Memory.single_port
      ?style
      ~name:"store"
      ~clock
      ~address
      ~write_enable:(input "we" 1)
      ~write_data:(input "d" 8)
      ~depth:1024
      ()
  | Some read_address ->
    Memory.simple_dual_port
      ?style
      ~name:"store"
      ~clock
      ~write_enable:(input "we" 1)
      ~write_address:address
      ~write_data:(input "d" 8)
      ~read_address
      ~depth:1024
      ()
;;

let%expect_test "a block memory, as Quartus reports it" =
  let clock = input "clock" 1 in
  declaration
    (Circuit.create_exn ~name:"store_top" [ output "q" (store ~clock ~style:`Block ()) ]);
  [%expect
    {|
    (* ramstyle="M9K" *)
    reg [7:0] store[0:1023];
    always @(posedge clock) begin
    store[address] <= d;
    assign _7 = store[address];
    always @(posedge clock) begin
    |}]
;;

let%expect_test "and the same memory refused the block RAM" =
  let clock = input "clock" 1 in
  declaration
    (Circuit.create_exn ~name:"store_top" [ output "q" (store ~clock ~style:`Logic ()) ]);
  [%expect
    {|
    (* ramstyle="logic" *)
    reg [7:0] store[0:1023];
    always @(posedge clock) begin
    store[address] <= d;
    assign _7 = store[address];
    always @(posedge clock) begin
    |}]
;;

let%expect_test "a simple dual port reads a second address" =
  let clock = input "clock" 1 in
  declaration
    (Circuit.create_exn
       ~name:"store_top"
       [ output "q" (store ~clock ~read_address:(input "read_address" 10) ()) ]);
  [%expect
    {|
    (* ramstyle="M9K" *)
    reg [7:0] store[0:1023];
    always @(posedge clock) begin
    store[address] <= d;
    assign _8 = store[read_address];
    always @(posedge clock) begin
    |}]
;;

let rom_contents = Array.init 8 ~f:(fun i -> Bits.of_int ~width:6 (63 - (i * 9)))

let%expect_test "the .mif a ROM writes" =
  print_string (Memory.mif_of_contents rom_contents);
  [%expect
    {|
    DEPTH = 8;
    WIDTH = 6;
    ADDRESS_RADIX = HEX;
    DATA_RADIX = BIN;
    CONTENT
    BEGIN
      0 : 111111;
      1 : 110110;
      2 : 101101;
      3 : 100100;
      4 : 011011;
      5 : 010010;
      6 : 001001;
      7 : 000000;
    END;
    |}]
;;

let%expect_test "a ROM contributes the file, the assignment and the configuration mode" =
  let (_ : Signal.t), build_inputs =
    Build_inputs.collect (fun () ->
      let scope = Scope.create ~flatten_design:false () in
      Memory.rom
        scope
        ~contents:rom_contents
        ~clock:(input "clock" 1)
        ~address:(input "address" 3))
  in
  List.iter (Build_inputs.assignments build_inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, contents) ->
    printf "file %s: %d bytes\n" name (String.length contents));
  [%expect
    {|
    set_global_assignment -name MIF_FILE rom.mif
    set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"
    file rom.mif: 192 bytes
    |}]
;;

let%expect_test "two ROMs in one design need different names" =
  let build names =
    Build_inputs.collect (fun () ->
      let scope = Scope.create ~flatten_design:false () in
      let clock = input "clock" 1 in
      List.map names ~f:(fun (name, contents) ->
        Memory.rom scope ?name ~contents ~clock ~address:(input "address" 3)))
  in
  let other = Array.init 8 ~f:(fun i -> Bits.of_int ~width:6 i) in
  let show f =
    match f () with
    | (_ : Signal.t list * Build_inputs.t) -> print_endline "no exception"
    | exception exn -> print_s [%sexp (exn : exn)]
  in
  show (fun () -> build [ Some "font", rom_contents; Some "gamma", other ]);
  show (fun () -> build [ None, rom_contents; None, other ]);
  [%expect
    {|
    no exception
    ("Two contributors generate different files under the same name"
     (file rom.mif) (hint "give one of them a different name"))
    |}]
;;

let%expect_test "a simulated ROM reads what the .mif holds" =
  let scope = Scope.create ~flatten_design:true () in
  let clock = input "clock" 1 in
  let address = input "address" 3 in
  let circuit =
    Circuit.create_exn
      ~name:"rom_top"
      [ output "q" (Memory.rom scope ~contents:rom_contents ~clock ~address) ]
  in
  let sim = Cyclesim.create circuit in
  let address = Cyclesim.in_port sim "address" in
  let q = Cyclesim.out_port ~clock_edge:After sim "q" in
  Array.iteri rom_contents ~f:(fun i expected ->
    address := Bits.of_int ~width:3 i;
    Cyclesim.cycle sim;
    printf
      "%d -> %s %s\n"
      i
      (Bits.to_bstr !q)
      (if Bits.equal !q expected then "" else "MISMATCH"));
  [%expect
    {|
    0 -> 111111
    1 -> 110110
    2 -> 101101
    3 -> 100100
    4 -> 011011
    5 -> 010010
    6 -> 001001
    7 -> 000000
    |}]
;;

let%expect_test "a simulated one-word ROM reads its word one cycle later" =
  let scope = Scope.create ~flatten_design:true () in
  let clock = input "clock" 1 in
  let circuit =
    Circuit.create_exn
      ~name:"rom_top"
      [ output
          "q"
          (Memory.rom
             scope
             ~contents:[| Bits.of_int ~width:8 69 |]
             ~clock
             ~address:(input "address" 1))
      ]
  in
  let sim = Cyclesim.create circuit in
  let q = Cyclesim.out_port ~clock_edge:After sim "q" in
  printf "before the first edge: %d\n" (Bits.to_int !q);
  Cyclesim.cycle sim;
  printf "after one edge: %d\n" (Bits.to_int !q);
  [%expect
    {|
    before the first edge: 0
    after one edge: 69
    |}]
;;

let%expect_test "a synthesised ROM instantiates the memory primitive" =
  let scope = Scope.create ~flatten_design:false () in
  let circuit =
    Circuit.create_exn
      ~name:"rom_top"
      [ output
          "q"
          (Memory.rom
             scope
             ~contents:rom_contents
             ~clock:(input "clock" 1)
             ~address:(input "address" 3))
      ]
  in
  Rtl.print Verilog circuit;
  [%expect
    {|
    module rom_top (
        address,
        clock,
        q
    );

        input [2:0] address;
        input clock;
        output [5:0] q;

        wire [5:0] _6;
        wire [5:0] _3;
        altsyncram
            #( .lpm_type("altsyncram"),
               .operation_mode("ROM"),
               .width_a(6),
               .widthad_a(3),
               .numwords_a(8),
               .outdata_reg_a("UNREGISTERED"),
               .clock_enable_input_a("BYPASS"),
               .clock_enable_output_a("BYPASS"),
               .address_aclr_a("NONE"),
               .outdata_aclr_a("NONE"),
               .init_file("rom.mif"),
               .ram_block_type("M9K"),
               .intended_device_family("MAX 10"),
               .lpm_hint("ENABLE_RUNTIME_MOD=NO") )
            rom
            ( .clock0(clock),
              .address_a(address),
              .q_a(_6[5:0]) );
        assign _3 = _6;
        assign q = _3;

    endmodule
    |}]
;;

(* Two memories of 8 by 131,072 words is 128 M9Ks each. Each alone would fit the 10M50's 182
   blocks. The pair does not, and fits the EP4CE115's 432. *)
let two_memories ?(style = `Block) ~single_port scope (i : Signal.t Board.I.t) =
  ignore scope;
  let depth = 131_072 in
  let address =
    Signal.uresize (Signal.concat_lsb (De10_lite.Switches.to_list i.switches)) 17
  in
  let memory name =
    single_port
      ?style:(Some style)
      ?name:(Some name)
      ?collision_mode:None
      ~clock:i.clock
      ~address
      ~write_enable:Signal.vdd
      ~write_data:(Signal.uresize address 8)
      ~depth
      ()
  in
  let a = memory "framebuffer" in
  let b = memory "bg_layer" in
  { Board.User_application.empty_output with
    leds = Signal.uresize Signal.(a ^: b) De10_lite.num_leds
  }
;;

let%expect_test "memories that each fit and together do not raise when emitted" =
  show_raise (fun () ->
    let (_ : Circuit.t), (_ : Scope.t), (_ : Build_inputs.t) =
      Board.Rtl_generator.circuit (two_memories ~single_port:Memory.single_port)
    in
    Signal.gnd);
  [%expect
    {|
    ("The design's memories do not fit the block RAM on this device"
     (device 10M50) (blocks_needed 256) (blocks_available 182)
     (memories
      (((name framebuffer) (width 8) (depth 131072) (blocks 128))
       ((name bg_layer) (width 8) (depth 131072) (blocks 128))))
     (hint "shrink the largest, lower a framebuffer's bpp, or move one off-chip"))
    |}]
;;

let%expect_test "and the board simulation raises the same" =
  show_raise (fun () ->
    let (_ : Board.Sim.t) =
      Board.Sim.create (two_memories ~single_port:Memory.single_port)
    in
    Signal.gnd);
  [%expect
    {|
    ("The design's memories do not fit the block RAM on this device"
     (device 10M50) (blocks_needed 256) (blocks_available 182)
     (memories
      (((name framebuffer) (width 8) (depth 131072) (blocks 128))
       ((name bg_layer) (width 8) (depth 131072) (blocks 128))))
     (hint "shrink the largest, lower a framebuffer's bpp, or move one off-chip"))
    |}]
;;

let design_with_memories f =
  snd
    (Build_inputs.collect (fun () ->
       let clock = input "clock" 1 in
       f ~clock))
;;

let large_memory single_port ?style ~clock () =
  single_port
    ?style
    ?name:None
    ?collision_mode:None
    ~clock
    ~address:(input "address" 17)
    ~write_enable:(input "we" 1)
    ~write_data:(input "d" 8)
    ~depth:131_072
    ()
;;

let%expect_test "the same pair fits the EP4CE115" =
  let build_inputs =
    design_with_memories (fun ~clock ->
      ignore (large_memory Cyclone_iv_e.single_port ~clock () : Signal.t);
      ignore (large_memory Cyclone_iv_e.single_port ~clock () : Signal.t))
  in
  print_s [%sexp (Cyclone_iv_e.check_design_fits build_inputs : unit Or_error.t)];
  [%expect {| (Ok ()) |}]
;;

let%expect_test "two identical memories count twice, and a logic memory not at all" =
  let build_inputs =
    design_with_memories (fun ~clock ->
      ignore (large_memory Memory.single_port ~clock () : Signal.t);
      ignore (large_memory Memory.single_port ~clock () : Signal.t);
      ignore (large_memory Memory.single_port ~style:`Logic ~clock () : Signal.t))
  in
  print_s
    [%sexp
      (Build_inputs.block_ram_uses build_inputs : Build_inputs.Block_ram_use.t list)
    , (Build_inputs.block_ram_blocks_used build_inputs : int)];
  [%expect
    {|
    ((((name memory) (width 8) (depth 131072) (blocks 128))
      ((name memory) (width 8) (depth 131072) (blocks 128)))
     256)
    |}]
;;

let%expect_test "a ROM counts toward the total" =
  let build_inputs =
    design_with_memories (fun ~clock ->
      let scope = Scope.create ~flatten_design:false () in
      ignore
        (Memory.rom
           scope
           ~name:"font"
           ~contents:rom_contents
           ~clock
           ~address:(input "address" 3)
         : Signal.t))
  in
  print_s
    [%sexp (Build_inputs.block_ram_uses build_inputs : Build_inputs.Block_ram_use.t list)];
  [%expect {| (((name font) (width 6) (depth 8) (blocks 1))) |}]
;;
