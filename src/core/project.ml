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

  (* MD5 over each file's name and contents, in the order [generated_files] lists them,
     cut to 32 bits. *)
  let identity_of_files ~dir files =
    List.concat_map files ~f:(fun file ->
      [ file; Stdio.In_channel.read_all (Stdlib.Filename.concat dir file) ])
    |> String.concat ~sep:"\000"
    |> Stdlib.Digest.string
    |> Stdlib.Digest.to_hex
    |> fun hex -> Int.of_string ("0x" ^ String.prefix hex 8)
  ;;

  let emit_hil create ~dir ~project ~quartus_version =
    (* The identity is a hash of the files, so it cannot be in the files it hashes. They
       are emitted once with identity 0, hashed, then emitted again with the hash. *)
    let first = emit (Hil.harness ~identity:0 create) ~dir ~project ~quartus_version in
    let identity = identity_of_files ~dir (generated_files ~project first) in
    let build_inputs =
      emit (Hil.harness ~identity create) ~dir ~project ~quartus_version
    in
    Manifest.write ~dir ~files:(generated_files ~project build_inputs);
    build_inputs, identity
  ;;

  let emit ?(hil = false) create ~dir ~project ~quartus_version =
    if hil
    then fst (emit_hil create ~dir ~project ~quartus_version)
    else (
      let build_inputs = emit create ~dir ~project ~quartus_version in
      Manifest.write ~dir ~files:(generated_files ~project build_inputs);
      build_inputs)
  ;;

  let emitted_files ~project build_inputs =
    generated_files ~project build_inputs @ [ Manifest.file_name ]
  ;;

  let combined_policy design_policy =
    Option.map design_policy ~f:(fun design_policy ->
      Message_policy.combine_all
        [ Message_policy.always_allowed; B.message_policy; design_policy ])
  ;;

  type flags =
    { emit_project : string option ref
    ; hil : bool ref
    ; output_file : string option ref
    ; project : string option ref
    ; version : string option ref
    ; compile : bool ref
    ; all_stages : bool ref
    ; program : bool ref
    ; flash : bool ref
    ; fit : bool ref
    ; sta : bool ref
    ; assemble : bool ref
    ; estimate : bool ref
    ; quartus_root : string option ref
    }

  let new_flags ?quartus_version () =
    { emit_project = ref None
    ; hil = ref false
    ; output_file = ref None
    ; project = ref None
    ; version = ref quartus_version
    ; compile = ref false
    ; all_stages = ref false
    ; program = ref false
    ; flash = ref false
    ; fit = ref false
    ; sta = ref false
    ; assemble = ref false
    ; estimate = ref false
    ; quartus_root = ref None
    }
  ;;

  let builtin_spec ~project_given flags =
    let { emit_project
        ; hil
        ; output_file
        ; project
        ; version
        ; compile
        ; all_stages
        ; program
        ; flash
        ; fit
        ; sta
        ; assemble
        ; estimate
        ; quartus_root
        }
      =
      flags
    in
    let project_doc =
      if project_given
      then "NAME  Project name (default set by the design)"
      else Printf.sprintf "NAME  Project name (default %s)" default_project_name
    in
    [ ( "-emit-project"
      , Stdlib.Arg.String (fun dir -> emit_project := Some dir)
      , "DIR  Write the Verilog and all three Quartus project files into DIR" )
    ; ( "-compile"
      , Stdlib.Arg.Set compile
      , "  Compile the emitted project, running only the stages whose inputs changed" )
    ; ( "-force"
      , Stdlib.Arg.Set all_stages
      , "  With -compile, -program or -flash, run every stage even if Quartus reports \
         nothing changed" )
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
    ; "-project", Stdlib.Arg.String (fun name -> project := Some name), project_doc
    ; ( "-quartus-version"
      , Stdlib.Arg.String (fun v -> version := Some v)
      , "V  Version to declare in the .qpf (default: the installed toolchain's)" )
    ; ( "-quartus-root"
      , Stdlib.Arg.String (fun dir -> quartus_root := Some dir)
      , "DIR  Use the Quartus install at DIR instead of looking for one" )
    ]
  ;;

  (* [Stdlib.Arg] adds these two itself. *)
  let reserved_keys = [ "-help"; "--help" ]

  let spec ~project_given ~extra_args flags =
    let builtin = builtin_spec ~project_given flags in
    let taken = reserved_keys @ List.map builtin ~f:(fun (key, _, _) -> key) in
    List.iter extra_args ~f:(fun (key, _, _) ->
      if List.mem taken key ~equal:String.equal
      then
        raise_s
          [%message
            "A design's extra argument has the same key as one of main's own"
              ~(key : string)
              ~hint:"rename the design's argument"]);
    (match
       List.find_a_dup extra_args ~compare:(fun (a, _, _) (b, _, _) -> String.compare a b)
     with
     | Some (key, _, _) ->
       raise_s [%message "A design gives the same extra argument twice" ~(key : string)]
     | None -> ());
    builtin @ extra_args
  ;;

  let usage_header () =
    Printf.sprintf
      "%s: generate RTL and Quartus project files for the %s.\nOptions:"
      (Stdlib.Filename.basename Stdlib.Sys.argv.(0))
      B.name
  ;;

  let usage ?(extra_args = []) ?project () =
    Stdlib.Arg.usage_string
      (spec ~project_given:(Option.is_some project) ~extra_args (new_flags ()))
      (usage_header ())
  ;;

  let main
        ?quartus_version
        ?message_policy
        ?(extra_args = [])
        ?project:default_project
        ?(argv = Stdlib.Sys.argv)
        create
    =
    let flags = new_flags ?quartus_version () in
    let spec = spec ~project_given:(Option.is_some default_project) ~extra_args flags in
    let anonymous argument =
      raise_s [%message "Unexpected argument" ~_:(argument : string)]
    in
    (try Stdlib.Arg.parse_argv ~current:(ref 0) argv spec anonymous (usage_header ()) with
     | Stdlib.Arg.Help message ->
       Stdio.print_string message;
       Stdlib.exit 0
     | Stdlib.Arg.Bad message ->
       Stdio.eprintf "%s" message;
       Stdlib.exit 2);
    let { emit_project
        ; hil
        ; output_file
        ; project
        ; version
        ; compile
        ; all_stages
        ; program
        ; flash
        ; fit
        ; sta
        ; assemble
        ; estimate
        ; quartus_root
        }
      =
      flags
    in
    let project =
      ref
        (match !project, default_project with
         | Some name, _ -> name
         | None, Some default -> Lazy.force default
         | None, None -> default_project_name)
    in
    let message_policy =
      combined_policy
        (if !hil
         then
           Option.map message_policy ~f:(fun policy ->
             Message_policy.combine Hil.message_policy policy)
         else message_policy)
    in
    let compile = !compile || !program || !flash in
    let runs_quartus = compile || !estimate || !fit || !sta || !assemble in
    let dir = Option.value !emit_project ~default:"build" in
    let toolchain = lazy (Toolchain.find ?hint:!quartus_root ()) in
    let toolchain_exn () = Build_flow.ok_or_die (force toolchain) in
    match !emit_project, runs_quartus with
    | None, false ->
      let (_ : Build_inputs.t) =
        Rtl_generator.generate
          (if !hil then Hil.harness create else create)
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
      let build_inputs = emit ~hil:!hil create ~dir ~project:!project ~quartus_version in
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
          let (_ : Report.t) =
            Build_flow.compile ~force:!all_stages toolchain ~dir ~project ~policy
          in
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

  let main_simple ?quartus_version ?message_policy ?extra_args ?project ?argv create =
    main ?quartus_version ?message_policy ?extra_args ?project ?argv (fun _scope input ->
      create input)
  ;;
end
