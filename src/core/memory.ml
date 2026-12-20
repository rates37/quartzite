open! Base
open Hardcaml

module Make (D : Device_intf.S) = struct
  module Attribute = D.Attribute

  let block_bits = Block_ram.bits D.block_ram
  let block_ram_bits = block_bits * D.block_ram_blocks
  let configurations = Block_ram.configurations D.block_ram

  let check_shape ~width ~depth =
    if width < 1 || depth < 1
    then
      raise_s
        [%message
          "A memory needs a positive width and depth"
            (width : int)
            (depth : int)
            ~hint:"there is no zero-width signal and no empty memory"]
  ;;

  let blocks_used ~width ~depth =
    check_shape ~width ~depth;
    List.map configurations ~f:(fun (block_width, block_depth) ->
      (width + block_width - 1) / block_width * ((depth + block_depth - 1) / block_depth))
    |> List.min_elt ~compare:Int.compare
    |> Option.value_exn
  ;;

  let check_fits ~width ~depth =
    check_shape ~width ~depth;
    let blocks = blocks_used ~width ~depth in
    if blocks <= D.block_ram_blocks
    then Ok ()
    else
      Or_error.error_s
        [%message
          "The memory is larger than the block RAM on this device"
            ~device:(D.part : string)
            ~family:(Family.to_string D.family : string)
            (width : int)
            (depth : int)
            ~requested_bits:(width * depth : int)
            ~available_bits:(block_ram_bits : int)
            ~blocks_needed:(blocks : int)
            ~blocks_available:(D.block_ram_blocks : int)
            ~block:(Block_ram.to_string D.block_ram : string)
            ~hint:
              "make it smaller, put it off-chip, or build it for a part with more block \
               RAM"]
  ;;

  let check_design_fits build_inputs =
    let uses = Build_inputs.block_ram_uses build_inputs in
    let blocks_needed = Build_inputs.block_ram_blocks_used build_inputs in
    if blocks_needed <= D.block_ram_blocks
    then Ok ()
    else (
      let memories =
        List.stable_sort uses ~compare:(fun (a : Build_inputs.Block_ram_use.t) b ->
          Int.compare b.blocks a.blocks)
      in
      Or_error.error_s
        [%message
          "The design's memories do not fit the block RAM on this device"
            ~device:(D.part : string)
            (blocks_needed : int)
            ~blocks_available:(D.block_ram_blocks : int)
            (memories : Build_inputs.Block_ram_use.t list)
            ~hint:"shrink the largest, lower a framebuffer's bpp, or move one off-chip"])
  ;;

  let contribute_block_ram_use ~name ~width ~depth =
    Build_inputs.contribute
      (Build_inputs.block_ram_use ~name ~width ~depth ~blocks:(blocks_used ~width ~depth))
  ;;

  let check_address ~name ~address ~depth =
    let expected = Signal.address_bits_for depth in
    if Signal.width address <> expected
    then
      raise_s
        [%message
          "A memory address is the wrong width for its depth"
            ~which:(name : string)
            (depth : int)
            ~address_width:(Signal.width address : int)
            ~(expected : int)
            ~hint:"use [Signal.address_bits_for depth]"]
  ;;

  let ram_style = function
    | `Block -> Attribute.Ram_style.block
    | `Logic -> Attribute.Ram_style.logic
  ;;

  let check_style style ~width ~depth =
    match style with
    | `Logic -> ()
    | `Block -> Or_error.ok_exn (check_fits ~width ~depth)
  ;;

  let create
        ?(style = `Block)
        ?name
        ?(collision_mode = Ram.Collision_mode.Read_before_write)
        ~write_ports
        ~read_ports
        ~depth
        ()
    =
    if Array.is_empty write_ports
    then
      raise_s
        [%message
          "A memory needs at least one write port"
            ~hint:
              "the data width comes from the first write port, so a memory nothing \
               writes has no width; a read-only memory is a [rom]"];
    let width = Signal.width write_ports.(0).Write_port.write_data in
    check_style style ~width ~depth;
    (match style with
     | `Logic -> ()
     | `Block ->
       contribute_block_ram_use ~name:(Option.value name ~default:"memory") ~width ~depth);
    Ram.create
      ~attributes:[ ram_style style ]
      ?name
      ~collision_mode
      ~size:depth
      ~write_ports
      ~read_ports
      ()
  ;;

  let single_port
        ?style
        ?name
        ?collision_mode
        ~clock
        ~address
        ~write_enable
        ~write_data
        ~depth
        ()
    =
    check_address ~name:"single_port" ~address ~depth;
    (create
       ?style
       ?name
       ?collision_mode
       ~write_ports:
         [| { Write_port.write_clock = clock
            ; write_address = address
            ; write_enable
            ; write_data
            }
         |]
       ~read_ports:
         [| { Read_port.read_clock = clock
            ; read_address = address
            ; read_enable = Signal.vdd
            }
         |]
       ~depth
       ()).(0)
  ;;

  let simple_dual_port
        ?style
        ?name
        ?collision_mode
        ?read_clock
        ?read_enable
        ~clock
        ~write_enable
        ~write_address
        ~write_data
        ~read_address
        ~depth
        ()
    =
    check_address ~name:"simple_dual_port write" ~address:write_address ~depth;
    check_address ~name:"simple_dual_port read" ~address:read_address ~depth;
    (create
       ?style
       ?name
       ?collision_mode
       ~write_ports:
         [| { Write_port.write_clock = clock; write_address; write_enable; write_data } |]
       ~read_ports:
         [| { Read_port.read_clock = Option.value read_clock ~default:clock
            ; read_address
            ; read_enable = Option.value read_enable ~default:Signal.vdd
            }
         |]
       ~depth
       ()).(0)
  ;;

  let contents_width contents =
    if Array.is_empty contents
    then raise_s [%message "A ROM needs at least one word of contents"];
    let width = Bits.width contents.(0) in
    Array.iteri contents ~f:(fun address word ->
      if Bits.width word <> width
      then
        raise_s
          [%message
            "Every word of a ROM is the same width"
              (address : int)
              ~word_width:(Bits.width word : int)
              ~expected:(width : int)]);
    width
  ;;

  let mif_of_contents contents =
    let width = contents_width contents in
    let buffer = Buffer.create (Array.length contents * (width + 16)) in
    let line = Buffer.add_string buffer in
    line (Printf.sprintf "DEPTH = %d;\n" (Array.length contents));
    line (Printf.sprintf "WIDTH = %d;\n" width);
    line "ADDRESS_RADIX = HEX;\n";
    line "DATA_RADIX = BIN;\n";
    line "CONTENT\nBEGIN\n";
    Array.iteri contents ~f:(fun address word ->
      line (Printf.sprintf "  %X : %s;\n" address (Bits.to_bstr word)));
    line "END;\n";
    Buffer.contents buffer
  ;;

  let rom ?(name = "rom") scope ~contents ~clock ~address =
    let width = contents_width contents in
    let depth = Array.length contents in
    Or_error.ok_exn (check_fits ~width ~depth);
    check_address ~name:"rom" ~address ~depth;
    contribute_block_ram_use ~name ~width ~depth;
    let mif = name ^ ".mif" in
    Build_inputs.contribute
      (Build_inputs.concat
         (Build_inputs.generated_file ~name:mif ~contents:(mif_of_contents contents)
          :: Build_inputs.mif_file mif
          :: List.map D.memory_initialisation_assignments ~f:(fun (name, value) ->
            Build_inputs.global_assignment ~name ~value)));
    let spec = Reg_spec.create () ~clock in
    if Scope.flatten_design scope
    then (
      let words =
        Array.to_list contents
        |> List.map ~f:(fun word -> Signal.of_constant (Bits.to_constant word))
      in
      Signal.reg
        spec
        (match words with
         | [ word ] -> word (* signal.mux raises with less than 2 inputs*)
         | words -> Signal.mux address words))
    else (
      let parameter name value = Parameter.create ~name ~value in
      let instantiation =
        Instantiation.create
          ()
          ~instance:name
          ~name:D.memory_primitive
          ~parameters:
            [ parameter "lpm_type" (String D.memory_primitive)
            ; parameter "operation_mode" (String "ROM")
            ; parameter "width_a" (Int width)
            ; parameter "widthad_a" (Int (Signal.width address))
            ; parameter "numwords_a" (Int depth)
              (* The block registers the address so an unregistered output gives one
                 cycle of read latency. *)
            ; parameter "outdata_reg_a" (String "UNREGISTERED")
            ; parameter "clock_enable_input_a" (String "BYPASS")
            ; parameter "clock_enable_output_a" (String "BYPASS")
            ; parameter "address_aclr_a" (String "NONE")
            ; parameter "outdata_aclr_a" (String "NONE")
            ; parameter "init_file" (String mif)
            ; parameter "ram_block_type" (String (Block_ram.to_string D.block_ram))
            ; parameter "intended_device_family" (String (Family.to_string D.family))
            ; parameter "lpm_hint" (String "ENABLE_RUNTIME_MOD=NO")
            ]
          ~inputs:[ "clock0", clock; "address_a", address ]
          ~outputs:[ "q_a", width ]
      in
      Map.find_exn instantiation "q_a")
  ;;
end
