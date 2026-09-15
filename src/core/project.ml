(* project.ml *)
open! Base

module Make (B : Board_intf.S) = struct
  module Rtl_generator = Rtl_generator.Make (B)
  module Constraints = Constraints.Make (B)

  let top_name = Rtl_generator.top_name

  let default_project_name =
    String.map (String.lowercase B.name) ~f:(fun c ->
      if Char.is_alphanum c then c else '_')
  ;;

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
    List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, contents) ->
      let path = Stdlib.Filename.concat dir name in
      (* A generated name may carry a directory, e.g. "ip/uart.qip", which is how IP
         generated into its own folder reaches the project. *)
      ensure_directory (Stdlib.Filename.dirname path);
      Stdio.Out_channel.write_all path ~data:contents);
    Constraints.write_all ~build_inputs ~dir ~project ~top:top_name ~quartus_version ();
    build_inputs
  ;;

  let emitted_files ~project build_inputs =
    ((top_name ^ ".v")
     :: List.map [ ".qsf"; ".sdc"; ".qpf" ] ~f:(fun extension -> project ^ extension))
    @ List.map (Build_inputs.files_to_write build_inputs) ~f:fst
  ;;

  let main ?quartus_version ?allowed_message_codes create =
    let emit_project = ref None in
    let output_file = ref None in
    let project = ref default_project_name in
    let version = ref quartus_version in
    let compile = ref false in
    let program = ref false in
    let flash = ref false in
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
    let dir = Option.value !emit_project ~default:"build" in
    let die error =
      Stdio.prerr_endline (Error.to_string_hum error);
      Stdlib.exit 1
    in
    (* Lazy because we only need to find Quartus if we're going to run it, or if no
       version was given for the .qpf. Writing out RTL and project files should work
       even on a machine with no Quartus installed. *)
    let toolchain = lazy (Toolchain.find ?hint:!quartus_root ()) in
    let toolchain_exn () =
      match force toolchain with
      | Ok toolchain -> toolchain
      | Error error -> die error
    in
    match !emit_project, compile with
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
             die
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
      if compile
      then (
        let toolchain = toolchain_exn () in
        match Toolchain.compile toolchain ~dir ~project:!project with
        | Error error -> die error
        | Ok report ->
          Stdio.printf "compiled\n%s%!" (Report.to_string_hum report);
          Option.iter allowed_message_codes ~f:(fun allowed ->
            match Report.assert_no_unexpected_messages report ~allowed with
            | () -> ()
            | exception exn -> die (Error.of_exn exn));
          let output_file extension =
            Stdlib.Filename.concat
              (Stdlib.Filename.concat dir "output_files")
              (!project ^ extension)
          in
          if !program
          then (
            let sof = output_file ".sof" in
            match Toolchain.program toolchain ~sof () with
            | Error error -> die error
            | Ok () -> Stdio.printf "programmed %s\n%!" sof);
          if !flash
          then (
            let sof = output_file ".sof" in
            match
              Or_error.bind
                (Toolchain.to_configuration_image
                   toolchain
                   ~sof
                   ~configuration_image:B.Device.configuration_image
                   ~device:B.device)
                ~f:(fun image ->
                  Or_error.map (Toolchain.program_flash toolchain ~image ()) ~f:(fun () ->
                    image))
            with
            | Error error -> die error
            | Ok image -> Stdio.printf "flashed %s\n%!" image))
  ;;

  let main_simple ?quartus_version ?allowed_message_codes create =
    main ?quartus_version ?allowed_message_codes (fun _scope input -> create input)
  ;;
end
