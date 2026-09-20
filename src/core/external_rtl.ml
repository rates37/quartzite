(* external_rtl.ml *)
open! Base
open Hardcaml

module Source = struct
  type t = Build_inputs.t

  let generated ~name ~contents =
    Build_inputs.combine
      (Build_inputs.generated_file ~name ~contents)
      (Build_inputs.source_file name)
  ;;

  let file ?name path =
    let name = Option.value name ~default:(Stdlib.Filename.basename path) in
    Build_inputs.combine
      (Build_inputs.file_to_copy ~name path)
      (Build_inputs.source_file name)
  ;;

  let copy_only ?name path = Build_inputs.file_to_copy ?name path
  let directory = Build_inputs.search_path
  let to_build_inputs t = t
end

module Make (X : sig
    val entity : string
    val sources : Source.t list

    module I : Interface.S
    module O : Interface.S
  end) =
struct
  module Instance = Instantiation.With_interface (X.I) (X.O)

  (* Combined once, when the functor is applied, so two sources under one name are an
     error where the module is declared rather than where it is instantiated. *)
  let build_inputs = Build_inputs.concat X.sources

  let create ?instance ?parameters ?simulation_model scope inputs =
    (* Contributed whether the module is being simulated or synthesised. A contribution
       made outside a collection goes nowhere, and a simulation has no project files. *)
    Build_inputs.contribute build_inputs;
    if Scope.flatten_design scope
    then (
      match simulation_model with
      | Some model -> model inputs
      | None ->
        raise_s
          [%message
            "This external RTL module has no simulation model"
              ~entity:(X.entity : string)
              ~hint:
                "Cyclesim cannot read the source file, so pass [~simulation_model] to \
                 describe the module in Hardcaml, or build the design in a scope that \
                 does not flatten"])
    else Instance.create ?instance ?parameters ~name:X.entity inputs
  ;;
end
