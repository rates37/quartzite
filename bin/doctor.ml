(* doctor.ml *)
open! Core
open Quartzite

let describe_host ~osrelease ~wsl_distro =
  let release = Option.map osrelease ~f:String.strip in
  let kernel = Option.value_map release ~default:"" ~f:(sprintf ", kernel %s") in
  let is_wsl =
    Option.value_map release ~default:false ~f:(fun release ->
      String.Caseless.is_substring release ~substring:"microsoft")
  in
  if not is_wsl
  then "Linux" ^ kernel
  else (
    (* WSL 2 kernels carry "WSL2" in the release string. WSL 1 has no real kernel and
       reports a fixed version ending in "Microsoft". *)
    let version =
      match release with
      | Some release when String.Caseless.is_substring release ~substring:"wsl2" ->
        "WSL 2"
      | _ -> "WSL 1"
    in
    let distro = Option.value_map wsl_distro ~default:"" ~f:(sprintf " (%s)") in
    version ^ distro ^ kernel)
;;

let line label value = printf "%-12s %s\n%!" label value

let run entries ?quartus_root ~dir () =
  let osrelease =
    Option.try_with (fun () -> In_channel.read_all "/proc/sys/kernel/osrelease")
  in
  line "host" (describe_host ~osrelease ~wsl_distro:(Sys.getenv "WSL_DISTRO_NAME"));
  match Toolchain.find ?hint:quartus_root () with
  | Error error ->
    line "quartus" "not found";
    print_endline (Error.to_string_hum error);
    false
  | Ok toolchain ->
    line
      "quartus"
      (sprintf "%s (version %s)" (Toolchain.root toolchain) (Toolchain.version toolchain));
    line
      ""
      (if Toolchain.is_windows_install toolchain
       then "a Windows install, run from WSL through interop"
       else "a Linux install");
    let resolved = Option.try_with (fun () -> Filename_unix.realpath dir) in
    let buildable =
      match Toolchain.check_build_directory toolchain ~dir with
      | Ok () ->
        line
          "build dir"
          (sprintf "%s: Quartus can build here" (Option.value resolved ~default:dir));
        true
      | Error error ->
        line "build dir" (sprintf "%s: Quartus cannot build here" dir);
        print_endline (Error.to_string_hum error);
        false
    in
    line
      "nios ii"
      (Option.value (Toolchain.nios2_tools_directory toolchain) ~default:"not installed");
    let chain =
      match Toolchain.cables toolchain with
      | Error error ->
        line "cables" "jtagconfig failed";
        print_endline (Error.to_string_hum error);
        false
      | Ok [] ->
        line "cables" "none attached";
        true
      | Ok cables ->
        let describe (device : Toolchain.Cable.Device.t) =
          let boards =
            match Board_entry.with_jtag_idcode entries device.idcode with
            | [] -> "no board quartzite knows"
            | boards ->
              List.map boards ~f:(fun (entry : Board_entry.t) ->
                let module B = (val entry.board) in
                sprintf "%s (-board %s)" B.name entry.id)
              |> String.concat ~sep:" or "
          in
          sprintf "%s, on a %s" device.name boards
        in
        (* One row per device, so a chain with two of them reports both with the position
           quartus_pgm takes. *)
        let rows =
          List.concat_map cables ~f:(fun (cable : Toolchain.Cable.t) ->
            match cable.devices with
            | [] -> [ sprintf "%d) %s: the chain did not read" cable.index cable.name ]
            | devices ->
              List.map devices ~f:(fun (device : Toolchain.Cable.Device.t) ->
                sprintf
                  "%d) %s, device %d: %s"
                  cable.index
                  cable.name
                  device.index
                  (describe device)))
        in
        List.iteri rows ~f:(fun i row -> line (if i = 0 then "cables" else "") row);
        true
    in
    buildable && chain
;;
