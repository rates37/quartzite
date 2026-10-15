open! Core
open Hardcaml

(* A fixed design for the golden top level. It reads every input and drives every fixed
   output (so it shows key inversion, the display packing with [dp] on top, the power-on
   reset, etc.). *)
module Golden_design (B : Quartzite.Board_intf.S) = struct
  module Rtl_generator = Quartzite.Rtl_generator.Make (B)
  module User_application = Rtl_generator.User_application

  let counter_width = 32

  let create _scope (i : Signal.t User_application.I.t) =
    let open Signal in
    let any_button =
      match B.Keys.to_list i.buttons with
      | [] -> gnd
      | buttons -> reduce (concat_msb buttons |> bits_msb) ~f:( |: )
    in
    let switches =
      match B.Switches.to_list i.switches with
      | [] -> zero counter_width
      | switches -> uresize (concat_msb switches) counter_width
    in
    let spec = Reg_spec.create ~clock:i.clock ~clear:i.clear () in
    let counter =
      reg_fb spec ~enable:any_button ~width:counter_width ~f:(fun d -> d +:. 1)
    in
    let value = counter ^: switches in
    { User_application.empty_output with
      leds = B.Leds.map B.Leds.port_widths ~f:(fun width -> uresize value width)
    ; seven_segment =
        List.map
          (Quartzite.Seven_segment.display_hex ~digits:B.num_seven_segment value)
          ~f:(fun glyph -> Quartzite.Seven_segment.with_decimal_point glyph any_button)
    }
  ;;
end

let () =
  let argv = Sys.get_argv () in
  let board = argv.(1) in
  let (module B : Quartzite.Board_intf.S) =
    match board with
    | "de10_lite" -> (module Quartzite_de10_lite.De10_lite)
    | "de2_115" -> (module Quartzite_de2_115.De2_115)
    | other -> raise_s [%message "unknown board" ~_:(other : string)]
  in
  let module Constraints = Quartzite.Constraints.Make (B) in
  match argv.(2) with
  | "qsf" -> print_string (Constraints.qsf ~project:board ~top:"top" ())
  | "sdc" -> print_string (Constraints.sdc ())
  | "qpf" -> print_string (Constraints.qpf ~project:board ~quartus_version:"18.1")
  | "v" ->
    let module Golden_design = Golden_design (B) in
    let (_ : Quartzite.Build_inputs.t) =
      Golden_design.Rtl_generator.generate
        Golden_design.create
        (To_channel Out_channel.stdout)
    in
    ()
  | "pads" ->
    (* The tristate wrapper. Every design on the board gets the same one, so the golden
       design stands in for all of them. *)
    let module Golden_design = Golden_design (B) in
    let _circuit, _scope, build_inputs =
      Golden_design.Rtl_generator.circuit Golden_design.create
    in
    List.iter
      (Quartzite.Build_inputs.files_to_write build_inputs)
      ~f:(fun (name, contents) ->
        if
          Option.equal
            String.equal
            (Some name)
            (Option.map Golden_design.Rtl_generator.wrapper_name ~f:(fun n -> n ^ ".v"))
        then print_string contents)
  | other -> raise_s [%message "unknown file kind" ~_:(other : string)]
;;
