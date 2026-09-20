(* project.ml *)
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
    (* The design's own module and everything under it go in one file. A design can add
       further sources through [Build_inputs], and each gets its own VERILOG_FILE. *)
    let build_inputs =
      Rtl_generator.generate
        create
        (To_file (Stdlib.Filename.concat dir (top_name ^ ".v")))
    in
    let write_into_project ~name ~contents =
      let path = Stdlib.Filename.concat dir name in
      (* A name may carry a directory, e.g. "ip/uart.qip", which is how IP generated into
         its own folder reaches the project. *)
      ensure_directory (Stdlib.Filename.dirname path);
      Stdio.Out_channel.write_all path ~data:contents
    in
    List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, contents) ->
      write_into_project ~name ~contents);
    (* A file the design named by its path on disk is copied in rather than referred to,
       so the project directory holds everything Quartus reads. A relative path is
       resolved against this program's working directory, which is why a failure says
       where it was looking. *)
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
    Constraints.write_all ~build_inputs ~dir ~project ~top:top_name ~quartus_version ();
    build_inputs
  ;;

  let generated_files ~project build_inputs =
    ((top_name ^ ".v")
     :: List.map [ ".qsf"; ".sdc"; ".qpf" ] ~f:(fun extension -> project ^ extension))
    @ List.map (Build_inputs.files_to_write build_inputs) ~f:fst
    @ List.map (Build_inputs.files_to_copy build_inputs) ~f:fst
  ;;

  let emit create ~dir ~project ~quartus_version =
    let build_inputs = emit create ~dir ~project ~quartus_version in
    (* Written last, so it records every file as it ended up on disk. Deleting the project
       later reads it to tell a generated file from one the user wrote or edited. *)
    Manifest.write ~dir ~files:(generated_files ~project build_inputs);
    build_inputs
  ;;

  let emitted_files ~project build_inputs =
    generated_files ~project build_inputs @ [ Manifest.file_name ]
  ;;

  (* A design's policy carries only what that design causes. The toolchain's and the
     board's are combined in here, so six examples do not repeat them, and the design's
     rules come last so it can override either. [None] still means "do not check", so a
     design that passes no policy gets no checking at all. *)
  let combined_policy design_policy =
    Option.map design_policy ~f:(fun design_policy ->
      Message_policy.combine_all
        [ Message_policy.always_allowed; B.message_policy; design_policy ])
  ;;

  let main ?quartus_version ?message_policy create =
    let message_policy = combined_policy message_policy in
    let emit_project = ref None in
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
    let compile = !compile || !program || !flash in
    (* Every one of these needs the project emitted first, and a Quartus install to run
       it with. Emitting alone is what happens when none was asked for. *)
    let runs_quartus = compile || !estimate || !fit || !sta || !assemble in
    let dir = Option.value !emit_project ~default:"build" in
    (* Lazy because we only need to find Quartus if we're going to run it, or if no
       version was given for the .qpf. Writing out RTL and project files should work
       even on a machine with no Quartus installed. *)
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
      (* Default to the version that's actually installed, since declaring one you don't
         have can cause problems (Quartus may attempt to open it, but it's not guaranteed
         to recover everything correctly). *)
      let quartus_version =
        match !version with
        | Some version -> version
        | None ->
          (match force toolchain with
           | Ok toolchain -> Toolchain.version toolchain
           | Error error ->
             (* Nothing else about emitting needs Quartus, only the .qpf's version field,
                so say what to do about it rather than just reporting no install. *)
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
        (* Run in the order the stages run in, so asking for several at once does the
           same thing as asking for them one after another. *)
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
          (* The board is known here, so its IDCODE finds it on the chain and neither
             flag has a cable or a chain position to pass. *)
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
