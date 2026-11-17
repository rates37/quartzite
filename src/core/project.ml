open! Base

module Make (B : Board_intf.S) = struct
  module Rtl_generator = Rtl_generator.Make (B)
  module Constraints = Constraints.Make (B)

  let top_name = Rtl_generator.top_name
  let default_project_name = B.sanitised_name

  let rec ensure_directory dir =
    if not (String.is_empty dir || Stdlib.Sys.file_exists dir)
    then (
      ensure_directory (Stdlib.Filename.dirname dir);
      Stdlib.Sys.mkdir dir 0o755)
  ;;

  let emit create ~dir ~project ~quartus_version =
    ensure_directory dir;
    let build_inputs =
      Rtl_generator.generate
        create
        (To_file (Stdlib.Filename.concat dir (top_name ^ ".v")))
    in
    let write_into_project ~name ~contents =
      (* name can include a directory, e.g., "ip/uart.qip" for IP generated into its own
         folder *)
      let path = Stdlib.Filename.concat dir name in
      ensure_directory (Stdlib.Filename.dirname path);
      Stdio.Out_channel.write_all path ~data:contents
    in
    List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, contents) ->
      write_into_project ~name ~contents);
    List.iter (Build_inputs.files_to_copy build_inputs) ~f:(fun (name, source) ->
      let contents =
        try Stdio.In_channel.read_all source with
        | Sys_error message ->
          raise_s
            [%message
              "Cannot read a file the design contributes to the project"
                ~file:(source : string)
                ~working_directory:(Stdlib.Sys.getcwd () : string)
                ~error:(message : string)
                ~hint:
                  "the path is resolved when this program runs, so give an absolute one \
                   or run from the directory it is relative to"]
      in
      write_into_project ~name ~contents);
    let project_directory =
      if Stdlib.Filename.is_relative dir
      then Stdlib.Filename.concat (Stdlib.Sys.getcwd ()) dir
      else dir
    in
    let build_inputs =
      Build_inputs.relative_search_paths build_inputs ~project_directory
    in
    Constraints.write_all ~build_inputs ~dir ~project ~top:top_name ~quartus_version ();
    build_inputs
  ;;

  let generated_files ~project build_inputs =
    ((top_name ^ ".v")
     :: List.map [ ".qsf"; ".sdc"; ".qpf" ] ~f:(fun extension -> project ^ extension))
    @ List.map (Build_inputs.files_to_write build_inputs) ~f:fst
    @ List.map (Build_inputs.files_to_copy build_inputs) ~f:fst
  ;;

  module Hil = Hil.Make (B)

  let emit ?(hil = false) create ~dir ~project ~quartus_version =
    let create = if hil then Hil.harness create else create in
    let build_inputs = emit create ~dir ~project ~quartus_version in
    Manifest.write ~dir ~files:(generated_files ~project build_inputs);
    build_inputs
  ;;

  let emitted_files ~project build_inputs =
    generated_files ~project build_inputs @ [ Manifest.file_name ]
  ;;

  let combined_policy design_policy =
    Option.map design_policy ~f:(fun design_policy ->
      Message_policy.combine_all
        [ Message_policy.always_allowed; B.message_policy; design_policy ])
  ;;

  let main ?quartus_version ?message_policy create =
    let emit_project = ref None in
    let hil = ref false in
    let output_file = ref None in
    let project = ref default_project_name in
    let version = ref quartus_version in
    let compile = ref false in
    let program = ref false in
    let flash = ref false in
    let fit = ref false in
    let sta = ref false in
    let assemble = ref false in
    let estimate = ref false in
    let quartus_root = ref None in
    let usage =
      Printf.sprintf
        "%s: generate RTL and Quartus project files for the %s.\nOptions:"
        (Stdlib.Filename.basename Stdlib.Sys.argv.(0))
        B.name
    in
    Stdlib.Arg.parse
      [ ( "-emit-project"
        , Stdlib.Arg.String (fun dir -> emit_project := Some dir)
        , "DIR  Write the Verilog and all three Quartus project files into DIR" )
      ; ( "-compile"
        , Stdlib.Arg.Set compile
        , "  Run a full Quartus compile on the emitted project" )
      ; "-program", Stdlib.Arg.Set program, "  Compile, then program the board over JTAG"
      ; ( "-flash"
        , Stdlib.Arg.Set flash
        , "  Compile, then write the design into configuration flash so it survives a \
           power cycle" )
      ; ( "-fit"
        , Stdlib.Arg.Set fit
        , "  Run the fitter alone on the emitted project, which needs a netlist from an \
           earlier -compile" )
      ; ( "-sta"
        , Stdlib.Arg.Set sta
        , "  Re-run timing analysis against the fit already there, in seconds. The fast \
           way to try a constraint" )
      ; ( "-assemble"
        , Stdlib.Arg.Set assemble
        , "  Write the bitstream from the fit already there" )
      ; ( "-estimate"
        , Stdlib.Arg.Set estimate
        , "  Estimate Fmax off an early placement, with no full fit and no bitstream" )
      ; ( "-hil"
        , Stdlib.Arg.Set hil
        , "  Build for hardware-in-the-loop tests: a host drives the switches and keys \
           over JTAG and reads the LEDs and displays. The physical switches and keys do \
           nothing" )
      ; ( "-o"
        , Stdlib.Arg.String (fun file -> output_file := Some file)
        , "FILE  Write Verilog to FILE instead of stdout" )
      ; ( "-project"
        , Stdlib.Arg.Set_string project
        , Printf.sprintf "NAME  Project name (default %s)" default_project_name )
      ; ( "-quartus-version"
        , Stdlib.Arg.String (fun v -> version := Some v)
        , "V  Version to declare in the .qpf (default: the installed toolchain's)" )
      ; ( "-quartus-root"
        , Stdlib.Arg.String (fun dir -> quartus_root := Some dir)
        , "DIR  Use the Quartus install at DIR instead of looking for one" )
      ]
      (fun argument -> raise_s [%message "Unexpected argument" ~_:(argument : string)])
      usage;
    let message_policy =
      combined_policy
        (if !hil
         then
           Option.map message_policy ~f:(fun policy ->
             Message_policy.combine Hil.message_policy policy)
         else message_policy)
    in
    let create = if !hil then Hil.harness create else create in
    let compile = !compile || !program || !flash in
    let runs_quartus = compile || !estimate || !fit || !sta || !assemble in
    let dir = Option.value !emit_project ~default:"build" in
    let toolchain = lazy (Toolchain.find ?hint:!quartus_root ()) in
    let toolchain_exn () = Build_flow.ok_or_die (force toolchain) in
    match !emit_project, runs_quartus with
    | None, false ->
      let (_ : Build_inputs.t) =
        Rtl_generator.generate
          create
          (match !output_file with
           | Some file -> To_file file
           | None -> To_channel Stdio.stdout)
      in
      ()
    | _ ->
      let quartus_version =
        match !version with
        | Some version -> version
        | None ->
          (match force toolchain with
           | Ok toolchain -> Toolchain.version toolchain
           | Error error ->
             Build_flow.die
               (Error.tag
                  error
                  ~tag:
                    "Need a version for the .qpf. Either point at a Quartus install with \
                     -quartus-root, or specify the version with -quartus-version"))
      in
      let build_inputs = emit create ~dir ~project:!project ~quartus_version in
      Stdio.printf "emitted %s into %s:\n" !project dir;
      List.iter (emitted_files ~project:!project build_inputs) ~f:(Stdio.printf "  %s\n");
      Stdio.Out_channel.flush Stdio.stdout;
      if runs_quartus
      then (
        let toolchain = toolchain_exn () in
        let policy = message_policy in
        let project = !project in
        if !estimate
        then (
          let (_ : Report.t) =
            Build_flow.early_timing_estimate toolchain ~dir ~project ~policy
          in
          ());
        if !fit
        then (
          let (_ : Quartus_message.t list) =
            Build_flow.fit toolchain ~dir ~project ~policy
          in
          ());
        if !sta
        then (
          let (_ : Report.t) = Build_flow.sta toolchain ~dir ~project ~policy in
          ());
        if !assemble
        then (
          let (_ : Quartus_message.t list) =
            Build_flow.assemble toolchain ~dir ~project ~policy
          in
          ());
        if compile
        then (
          let (_ : Report.t) = Build_flow.compile toolchain ~dir ~project ~policy in
          let sof = Build_flow.sof ~dir ~project in
          (* The device IDCODE locates the board on the JTAG chain so neither needs a
             cable / chain position. *)
          let jtag_idcode = B.Device.jtag_idcode in
          if !program then Build_flow.program toolchain ~sof ~jtag_idcode ();
          if !flash
          then
            Build_flow.flash
              toolchain
              ~sof
              ~configuration_image:B.Device.configuration_image
              ~device:B.device
              ~jtag_idcode
              ()))
  ;;

  let main_simple ?quartus_version ?message_policy create =
    main ?quartus_version ?message_policy (fun _scope input -> create input)
  ;;
end
