(* test_toolchain.ml *)
open! Core
open Quartzite

(* These tests touch the machine they run on, where CI has no Quartus, a developer machine
   may have a different version, and a board may or may not be plugged in. So they are
   written to print nothing when everything is as it should be, and to complain only when
   an invariant is actually violated, the same shape as [Reference_qsf.check].

   The alternative, printing what was found, makes the expectation a description of one
   machine at one moment: plugging in a DE10-Lite was enough to fail a suite that had
   passed minutes earlier. dune also will not re-run these when only the hardware
   changes, since a USB port is not a build dependency: [dune runtest --force] is what
   exercises them. *)

let installed = lazy (Toolchain.find ())

let%expect_test "an install that is found is usable" =
  (match force installed with
   (* No Quartus on this machine. Nothing to check, and not a failure. *)
   | Error _ -> ()
   | Ok toolchain ->
     let version = Toolchain.version toolchain in
     if List.length (String.split version ~on:'.') <> 3
     then
       print_s
         [%message
           "Version should come from version.txt, not from the directory name"
             ~_:(version : string)];
     let quartus_sh = Toolchain.bin toolchain "quartus_sh" in
     if not (Stdlib.Sys.file_exists quartus_sh)
     then print_s [%message "Resolved a tool that is not there" ~_:(quartus_sh : string)]);
  [%expect {| |}]
;;

let%expect_test "a directory named like an install is not evidence of one" =
  (* /mnt/c/intelFPGA/18.1 on this machine holds only ModelSim, no Quartus. Pointing
     -quartus-root at it has to fail: we were told where to look, so quietly using some
     other install instead would be worse than an error. *)
  let decoy = "/mnt/c/intelFPGA/18.1" in
  if Stdlib.Sys.file_exists decoy
  then (
    match Toolchain.find ~hint:decoy () with
    | Error error ->
      if not (String.is_substring (Error.to_string_hum error) ~substring:"checked")
      then print_s [%message "Error doesn't say what it checked" ~_:(error : Error.t)]
    | Ok toolchain ->
      print_s
        [%message
          "Accepted a directory with no Quartus in it"
            ~_:(Toolchain.root toolchain : string)]);
  [%expect {| |}]
;;

let%expect_test "the search doesn't read anything it wasn't pointed at" =
  (* The point of the hardcoded location list: this should never list the root of a drive,
     a home directory or /opt. Rather than trying to observe syscalls, check the shape of
     what gets searched. Every path is a vendor directory with a version under it. *)
  match Toolchain.find () with
  | Error _ -> [%expect.unreachable]
  | Ok toolchain ->
    let root = Toolchain.root toolchain in
    (* .../<vendor>/<version>/quartus, so the vendor name is three components up. *)
    let vendor =
      Stdlib.Filename.basename (Stdlib.Filename.dirname (Stdlib.Filename.dirname root))
    in
    if
      not
        (List.mem [ "intelFPGA_lite"; "intelFPGA"; "altera" ] vendor ~equal:String.equal)
    then print_s [%message "Found somewhere unexpected" ~root ~vendor];
    [%expect {| |}]
;;

let%expect_test "both tool trees are searched" =
  (match force installed with
   | Error _ -> ()
   | Ok toolchain ->
     (* [elf2flash] is only in ../nios2eds/bin, so resolving it proves that tree is
        searched. [nios2-terminal], despite the name, is in quartus/bin64 on this install,
        which is exactly why both directories have to be looked in. *)
     List.iter
       [ "quartus_sh", "bin64"; "elf2flash", "nios2eds" ]
       ~f:(fun (tool, expected) ->
         match Toolchain.bin toolchain tool with
         | path ->
           if not (String.is_substring path ~substring:expected)
           then
             print_s [%message "Tool resolved somewhere unexpected" ~tool ~path ~expected]
         | exception exn -> print_s [%message "Tool did not resolve" ~tool ~_:(exn : exn)]));
  [%expect {| |}]
;;

let%expect_test "a missing tool fails with the directories it searched" =
  (match force installed with
   | Error _ -> ()
   | Ok toolchain ->
     (match Toolchain.bin toolchain "definitely_not_a_quartus_tool" with
      | path -> print_s [%message "Unexpectedly resolved" ~_:(path : string)]
      | exception exn ->
        if not (String.is_substring (Exn.to_string exn) ~substring:"searched")
        then print_s [%message "Error does not say where it looked" ~_:(exn : exn)]));
  [%expect {| |}]
;;

let%expect_test "the JTAG chain enumerates, whether or not a board is attached" =
  (match force installed with
   | Error _ -> ()
   | Ok toolchain ->
     (match Toolchain.cables toolchain with
      | Error error -> print_s [%sexp (error : Error.t)]
      | Ok cables ->
        (* Nothing attached is a legitimate answer, so the invariant is about shape. *)
        List.iter cables ~f:(fun cable ->
          if cable.index < 1 || String.is_empty cable.name
          then print_s [%message "Malformed cable" ~_:(cable : Toolchain.Cable.t)])));
  [%expect {| |}]
;;

let%expect_test "a Windows install refuses a Linux-side build directory" =
  (match force installed with
   | Error _ -> ()
   | Ok toolchain ->
     let windows_install = String.is_prefix (Toolchain.root toolchain) ~prefix:"/mnt/" in
     (* A Linux install doesn't have this restriction. *)
     if windows_install
     then (
       (* /tmp is on the Linux side of WSL, where a Windows executable cannot open files. *)
       let linux_side = Core_unix.mkdtemp "/tmp/quartzite_visibility" in
       (match Toolchain.check_build_directory toolchain ~dir:linux_side with
        | Ok () ->
          print_s [%message "Accepted a directory Windows cannot see" ~linux_side]
        | Error error ->
          let message = Error.to_string_hum error in
          if not (String.is_substring message ~substring:"/mnt/c")
          then
            print_s
              [%message
                "Error does not say where to move the project" ~_:(error : Error.t)]);
       Core_unix.rmdir linux_side;
       (* A symlink from a Windows-visible path to a Linux-side one has to be resolved,
          or it slips past the check. *)
       let linux_side = Core_unix.mkdtemp "/tmp/quartzite_visibility" in
       let link = Core_unix.mkdtemp "quartzite_link" in
       Core_unix.rmdir link;
       Core_unix.symlink ~target:linux_side ~link_name:link;
       (match Toolchain.check_build_directory toolchain ~dir:link with
        | Ok () -> print_s [%message "A symlink got past the check" ~link ~linux_side]
        | Error _ -> ());
       Core_unix.unlink link;
       Core_unix.rmdir linux_side;
       (* The directory this test runs in is under /mnt/, so it has to pass. *)
       match Toolchain.check_build_directory toolchain ~dir:"." with
       | Ok () -> ()
       | Error error ->
         print_s [%message "Refused a directory Windows can see" ~_:(error : Error.t)]));
  [%expect {| |}]
;;

let%expect_test "flash operations follow the image type" =
  let show image =
    printf !"%s: %{sexp: string Or_error.t}\n" image (Toolchain.flash_operations image)
  in
  show "build/output_files/blinker.pof";
  show "blinker.jic";
  show "blinker.sof";
  show "blinker";
  [%expect
    {|
    build/output_files/blinker.pof: (Ok P)
    blinker.jic: (Ok IPV)
    blinker.sof: (Error
     ("Not a configuration image" blinker.sof
      (expected "a .pof (MAX 10) or a .jic (an EPCS/EPCQ configuration device)")))
    blinker: (Error
     ("Not a configuration image" blinker
      (expected "a .pof (MAX 10) or a .jic (an EPCS/EPCQ configuration device)")))
    |}]
;;

let%expect_test "a conversion that cannot work is reported as an error" =
  (* quartus_cpf reports the actual reason on a line that doesn't start with "Error", so
     the check that a failed conversion fails rests on the summary line and the exit
     status. Feeding it something that is not a .sof exercises that. *)
  match force installed with
  | Error _ -> ()
  | Ok toolchain ->
    (* Under the current directory, not /tmp. A Windows Quartus run from WSL cannot see
       the Linux side of the filesystem, and a conversion that failed because the tool
       never found the file would prove nothing about the error path. *)
    let dir = Core_unix.mkdtemp "quartus_cpf" in
    let sof = dir ^/ "not_really.sof" in
    Out_channel.write_all sof ~data:"this is not a bitstream\n";
    (match Toolchain.to_pof toolchain ~sof ~pof:(dir ^/ "not_really.pof") with
     | Ok () -> print_s [%message "Converted a file that is not a .sof"]
     | Error error ->
       let message = Error.to_string_hum error in
       if not (String.is_substring message ~substring:"quartus_cpf")
       then print_s [%message "Error doesn't name the tool" ~_:(error : Error.t)]);
    (* quartus_cpf leaves a log behind as well as whatever it wrote. *)
    Array.iter (Stdlib.Sys.readdir dir) ~f:(fun entry -> Stdlib.Sys.remove (dir ^/ entry));
    Core_unix.rmdir dir;
    [%expect {| |}]
;;

let%expect_test "a run is not judged on an earlier run's messages" =
  (* reference/unfittable.fit.qmsg is what the fitter wrote for a DE10-Lite blinker with
     ledr[0] assigned 2.5 V in a 3.3-V bank: one warning and two errors. Left in db/, it
     is what a later run that dies in the mapper, or one that succeeds outright, would be
     judged on, since a compile reads every db/<project>.*.qmsg. *)
  let dir = Core_unix.mkdtemp "quartzite_stale_db" in
  let db = dir ^/ "db" in
  Core_unix.mkdir db;
  let stale = In_channel.read_all "reference/unfittable.fit.qmsg" in
  Out_channel.write_all (db ^/ "blinker.fit.qmsg") ~data:stale;
  (* A second project sharing the build directory, and a file that is not a message. *)
  Out_channel.write_all (db ^/ "other.fit.qmsg") ~data:stale;
  Out_channel.write_all (db ^/ "blinker.db_info") ~data:"nothing to parse\n";
  let errors project =
    Quartus_message.of_db_dir ~project db
    |> ok_exn
    |> List.count ~f:(fun (message : Quartus_message.t) ->
      Quartus_message.equal_severity message.severity Error)
  in
  printf "before: blinker %d, other %d\n" (errors "blinker") (errors "other");
  Toolchain.clear_messages ~dir ~project:"blinker";
  printf "after:  blinker %d, other %d\n" (errors "blinker") (errors "other");
  let remaining = Stdlib.Sys.readdir db in
  Array.sort remaining ~compare:String.compare;
  print_s [%message "" ~left:(remaining : string array)];
  Array.iter remaining ~f:(fun entry -> Stdlib.Sys.remove (db ^/ entry));
  Core_unix.rmdir db;
  Core_unix.rmdir dir;
  (* A directory with no db/ in it at all is what a first compile starts from. *)
  Toolchain.clear_messages ~dir ~project:"blinker";
  [%expect
    {|
    before: blinker 2, other 2
    after:  blinker 0, other 2
    (left (blinker.db_info other.fit.qmsg))
    |}]
;;

let%expect_test "[sta] with no fit to analyse fails, naming the tool" =
  (* The stage functions cannot be checked against a real project without a compile, which
     is minutes. What can be checked cheaply is that a stage given nothing to work on
     reports the tool that refused, rather than returning a report read from whatever was
     already in the directory. [fit] and [assemble] go through the same [run_stage]. *)
  match force installed with
  | Error _ -> ()
  | Ok toolchain ->
    (* Under the current directory, not /tmp: a Windows Quartus cannot see the Linux side
       of WSL, and a stage that failed to find the directory would prove nothing. *)
    let dir = Core_unix.mkdtemp "quartzite_stage" in
    (match Toolchain.sta ~on_output:ignore toolchain ~dir ~project:"nothing_here" with
     | Ok _ -> print_s [%message "Analysed timing with no project"]
     | Error error ->
       if not (String.is_substring (Error.to_string_hum error) ~substring:"quartus_sta")
       then print_s [%message "Error does not name the tool" ~_:(error : Error.t)]);
    (* A stage that got as far as starting leaves a db/ and a log behind. *)
    let rec remove path =
      if Stdlib.Sys.is_directory path
      then (
        Array.iter (Stdlib.Sys.readdir path) ~f:(fun entry -> remove (path ^/ entry));
        Core_unix.rmdir path)
      else Stdlib.Sys.remove path
    in
    remove dir;
    [%expect {| |}]
;;

let%expect_test "[jtagconfig] output parses" =
  let module Cable = Toolchain.Cable in
  let show what output =
    printf "%s:\n" what;
    match Cable.parse output with
    | [] -> print_endline "  (no cables)"
    | cables -> List.iter cables ~f:(fun c -> printf !"  %{sexp: Cable.t}\n" c)
  in
  show "nothing attached" "No JTAG hardware available\n";
  (* Captured from a real DE10-Lite, CRLF and all. *)
  show
    "a DE10-Lite on USB-0"
    "1) USB-Blaster [USB-0]\r\n  031050DD   10M50DA(.|ES)/10M50DC\r\n\r\n";
  (* The case the retry exists for: the cable is there but the chain did not read. *)
  show
    "chain broken"
    "1) USB-Blaster [USB-0]\n  Unable to read device chain - JTAG chain broken\n";
  (* The second line is what a real DE2-115 reports: its EP4CE115 shares an IDCODE with the
     EP3C120 and the 10CL120, and jtagconfig names it after them. *)
  show
    "two cables"
    "1) USB-Blaster [USB-0]\n\
    \  031050DD   10M50DA(.|ES)/10M50DC\n\
     2) USB-Blaster [USB-1]\n\
    \  020F70DD   10CL120(Y|Z)/EP3C120/..\n";
  (* A chain with a device ahead of the FPGA, which is what [device_index] exists for.
     TODO: no such chain has been captured from a real board. This is the DE10-Lite
     capture with a second device line added, so the shape is right and the exact
     spacing jtagconfig uses for a second device is not confirmed. *)
  show
    "two devices on one chain"
    "1) USB-Blaster [USB-0]\n\
    \  020B40DD   EPM240/EPM570\n\
    \  020F70DD   10CL120(Y|Z)/EP3C120/..\n";
  [%expect
    {|
    nothing attached:
      (no cables)
    a DE10-Lite on USB-0:
      ((index 1) (name "USB-Blaster [USB-0]")
     (devices (((index 1) (idcode 0x031050DD) (name "10M50DA(.|ES)/10M50DC")))))
    chain broken:
      ((index 1) (name "USB-Blaster [USB-0]") (devices ()))
    two cables:
      ((index 1) (name "USB-Blaster [USB-0]")
     (devices (((index 1) (idcode 0x031050DD) (name "10M50DA(.|ES)/10M50DC")))))
      ((index 2) (name "USB-Blaster [USB-1]")
     (devices (((index 1) (idcode 0x020F70DD) (name "10CL120(Y|Z)/EP3C120/..")))))
    two devices on one chain:
      ((index 1) (name "USB-Blaster [USB-0]")
     (devices
      (((index 1) (idcode 0x020B40DD) (name EPM240/EPM570))
       ((index 2) (idcode 0x020F70DD) (name "10CL120(Y|Z)/EP3C120/..")))))
    |}]
;;

let%expect_test "a device is selected by IDCODE, wherever it is on the chain" =
  let module Cable = Toolchain.Cable in
  let de10_lite = 0x031050DD in
  let select what output ~jtag_idcode =
    printf "%s:\n" what;
    match Cable.select (Cable.parse output) ~jtag_idcode with
    | Ok (cable, device) ->
      printf "  -cable %s -device-index %d\n" cable.name device.index
    | Error error -> printf !"  %{sexp: Error.t}\n" error
  in
  let two_cables =
    "1) USB-Blaster [USB-1]\n\
    \  020F70DD   10CL120(Y|Z)/EP3C120/..\n\
     2) USB-Blaster [USB-0]\n\
    \  031050DD   10M50DA(.|ES)/10M50DC\n"
  in
  select "a DE10-Lite on the second cable" two_cables ~jtag_idcode:de10_lite;
  select
    "behind another device on the chain"
    "1) USB-Blaster [USB-0]\n\
    \  020B40DD   EPM240/EPM570\n\
    \  031050DD   10M50DA(.|ES)/10M50DC\n"
    ~jtag_idcode:de10_lite;
  (* The revision bits differ, and a device module's IDCODE still matches. *)
  select
    "another silicon revision"
    "1) USB-Blaster [USB-0]\n  131050DD   10M50DA(.|ES)/10M50DC\n"
    ~jtag_idcode:de10_lite;
  select
    "the board is not on the chain"
    "1) USB-Blaster [USB-0]\n  020F70DD   10CL120(Y|Z)/EP3C120/..\n"
    ~jtag_idcode:de10_lite;
  select "nothing attached" "No JTAG hardware available\n" ~jtag_idcode:de10_lite;
  select
    "two of the same board"
    "1) USB-Blaster [USB-0]\n\
    \  031050DD   10M50DA(.|ES)/10M50DC\n\
     2) USB-Blaster [USB-1]\n\
    \  031050DD   10M50DA(.|ES)/10M50DC\n"
    ~jtag_idcode:de10_lite;
  [%expect
    {|
    a DE10-Lite on the second cable:
      -cable USB-Blaster [USB-0] -device-index 1
    behind another device on the chain:
      -cable USB-Blaster [USB-0] -device-index 2
    another silicon revision:
      -cable USB-Blaster [USB-0] -device-index 1
    the board is not on the chain:
      ("No device on the JTAG chain has the board's IDCODE" (expected 0x031050DD)
     (chain ("1) USB-Blaster [USB-0]: 1. 10CL120(Y|Z)/EP3C120/.. (0x020F70DD)"))
     (hint
      "check the board is powered and its USB-Blaster is plugged in, or pass -cable and -device-index"))
    nothing attached:
      ("No device on the JTAG chain has the board's IDCODE" (expected 0x031050DD)
     (chain ())
     (hint
      "check the board is powered and its USB-Blaster is plugged in, or pass -cable and -device-index"))
    two of the same board:
      ("More than one device on the JTAG chain has the board's IDCODE"
     (expected 0x031050DD)
     (candidates
      ("-cable USB-Blaster [USB-0] -device-index 1"
       "-cable USB-Blaster [USB-1] -device-index 1"))
     (hint "pass -cable and -device-index to say which one"))
    |}]
;;

(* [clean] runs nothing, so a project directory can be built by hand here: the files
   [Project.emit] writes, with the manifest it leaves beside them, and a few of the things
   Quartus and a seed sweep put there afterwards. *)
let emit_project ~dir =
  let module Board = Design.Make (Quartzite_de10_lite.De10_lite) in
  let (_ : Build_inputs.t) =
    Board.Project.emit
      (fun _scope (i : _ Board.User_application.I.t) ->
         { Board.User_application.empty_output with leds = i.switches })
      ~dir
      ~project:"blinker"
      ~quartus_version:"18.1.0"
  in
  List.iter [ "db"; "output_files"; "seeds" ] ~f:(fun directory ->
    Core_unix.mkdir (dir ^/ directory));
  Out_channel.write_all (dir ^/ "db" ^/ "blinker.map.qmsg") ~data:"";
  Out_channel.write_all (dir ^/ "output_files" ^/ "blinker.sof") ~data:"";
  Out_channel.write_all (dir ^/ "seeds" ^/ "compile.log") ~data:""
;;

let list_directory dir =
  Stdlib.Sys.readdir dir
  |> Array.to_list
  |> List.sort ~compare:String.compare
  |> List.iter ~f:(printf "  %s\n")
;;

let rec remove_tree path =
  if Stdlib.Sys.is_directory path
  then (
    Array.iter (Stdlib.Sys.readdir path) ~f:(fun entry -> remove_tree (path ^/ entry));
    Core_unix.rmdir path)
  else Stdlib.Sys.remove path
;;

(* mkdtemp names the directory after the process, so an error naming it is not something an
   expect test can hold. *)
let clean ~dir ~all ~force =
  match Toolchain.clean ~dir ~all ~force with
  | Ok result -> print_string (Toolchain.Clean.to_string_hum result)
  | Error error ->
    print_endline
      (String.substr_replace_all (Error.to_string_hum error) ~pattern:dir ~with_:"DIR")
;;

let%expect_test "[clean] deletes what a build left and leaves the project" =
  let dir = Core_unix.mkdtemp "quartzite_clean" in
  emit_project ~dir;
  (* Something the user put in the project directory themselves. *)
  Out_channel.write_all (dir ^/ "notes.txt") ~data:"mine\n";
  clean ~dir ~all:false ~force:false;
  print_endline "left:";
  list_directory dir;
  remove_tree dir;
  [%expect
    {|
    removed seeds/
    removed db/
    removed output_files/
    left:
      blinker.qpf
      blinker.qsf
      blinker.sdc
      de10_lite_top.v
      notes.txt
      quartzite-manifest.txt
    |}]
;;

let%expect_test "[clean -all] keeps a file that has been edited since" =
  let dir = Core_unix.mkdtemp "quartzite_clean_all" in
  emit_project ~dir;
  Out_channel.write_all (dir ^/ "notes.txt") ~data:"mine\n";
  (* A constraint added to the generated .sdc by hand is work [clean] must not throw
     away. *)
  Out_channel.write_all
    (dir ^/ "blinker.sdc")
    ~data:
      (In_channel.read_all (dir ^/ "blinker.sdc")
       ^ "\nset_false_path -from [all_inputs]\n");
  clean ~dir ~all:true ~force:false;
  print_endline "left:";
  list_directory dir;
  (* The .qpf is gone, so a second [clean] has nothing it will act on. *)
  clean ~dir ~all:true ~force:false;
  remove_tree dir;
  [%expect
    {|
    removed seeds/
    removed db/
    removed output_files/
    removed de10_lite_top.v
    removed blinker.qsf
    removed blinker.qpf
    removed quartzite-manifest.txt
    kept blinker.sdc: changed since quartzite wrote it
    left:
      blinker.sdc
      notes.txt
    ("Not a Quartus project directory" DIR
     (looked_for "a .qpf")
     (hint
      "clean only deletes from a directory a project was emitted into, so pass the directory the .qsf, .sdc and .qpf are in"))
    |}]
;;

let%expect_test "[clean -all -force] deletes an edited file too" =
  let dir = Core_unix.mkdtemp "quartzite_clean_force" in
  emit_project ~dir;
  Out_channel.write_all (dir ^/ "blinker.sdc") ~data:"edited\n";
  clean ~dir ~all:true ~force:true;
  print_endline "left:";
  list_directory dir;
  remove_tree dir;
  [%expect
    {|
    removed seeds/
    removed db/
    removed output_files/
    removed de10_lite_top.v
    removed blinker.qsf
    removed blinker.sdc
    removed blinker.qpf
    removed quartzite-manifest.txt
    left:
    |}]
;;

let%expect_test "[clean -all] with no manifest says what to do about it" =
  let dir = Core_unix.mkdtemp "quartzite_clean_manifest" in
  emit_project ~dir;
  Stdlib.Sys.remove (dir ^/ Manifest.file_name);
  clean ~dir ~all:true ~force:false;
  (* The refusal is over the files, and the directories are still there. *)
  print_endline "left:";
  list_directory dir;
  remove_tree dir;
  [%expect
    {|
    ("Without a manifest nothing here can be told apart from a file you wrote yourself. -force removes the directory's contents anyway"
     (("No quartzite manifest in this directory"
       (expected DIR/quartzite-manifest.txt)
       (hint
        "one is written when the project is emitted, so a directory from an earlier version of quartzite has none"))
      (Sys_error
       "DIR/quartzite-manifest.txt: No such file or directory")))
    left:
      blinker.qpf
      blinker.qsf
      blinker.sdc
      db
      de10_lite_top.v
      output_files
      seeds
    |}]
;;

let%expect_test "IDCODEs compare without the revision bits" =
  let same a b = printf "0x%08X 0x%08X  %b\n" a b (Toolchain.Cable.same_part a b) in
  same 0x031050DD 0x031050DD;
  same 0x031050DD 0x131050DD;
  same 0x031050DD 0x020F70DD;
  [%expect
    {|
    0x031050DD 0x031050DD  true
    0x031050DD 0x131050DD  true
    0x031050DD 0x020F70DD  false
    |}]
;;

let%expect_test "a ModelSim that is found is an executable, not a directory name" =
  (match force installed with
   | Error _ -> ()
   | Ok toolchain ->
     (match Toolchain.vsim toolchain with
      (* No ModelSim on this machine. It is a component of the Quartus installer rather
         than part of Quartus, so an install without one is normal. *)
      | Error _ -> ()
      | Ok vsim ->
        if not (Stdlib.Sys.file_exists vsim)
        then print_s [%message "vsim does not exist" ~vsim];
        if not (String.is_substring vsim ~substring:"vsim")
        then print_s [%message "Not the tool that was asked for" ~vsim]));
  [%expect {| |}]
;;
