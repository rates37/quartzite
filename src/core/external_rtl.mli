(* external_rtl.mli *)
open! Base
open Hardcaml

(** Verilog, VHDL or vendor IP that was not written in Hardcaml, wired into a design and
    into the Quartus project from one declaration.

    Instantiating a module and putting its file in the project are two halves of the same
    fact, and doing one without the other fails several minutes into a compile with
    "Error (12006): Node instance ... instantiates undefined entity". [Make] takes the
    entity name, its ports and where its source lives, and produces a [create] that does
    both:

    {[
      module Uart = External_rtl.Make (struct
          let entity = "uart_rx"
          let sources = [ External_rtl.Source.file "rtl/uart_rx.v" ]

          module I = Uart_ports.I
          module O = Uart_ports.O
        end)
    ]}

    The port names of [I] and [O] are the port names of the module in the file, and their
    widths are its widths. Nothing checks that against the source, so a mismatch is an
    "Error (12003)" from the analyser naming the port.

    {2 Simulation}

    Cyclesim has no model of a module it only has Verilog for, so a design holding one
    cannot be simulated unless it says what the module does. [create] takes
    [~simulation_model] and calls it instead of instantiating whenever the scope flattens,
    which is the scope [Board_sim] builds. Without one, simulating raises and names the
    entity, rather than producing a circuit whose outputs are silently zero. *)

(** Where the source of an external module lives, and what the .qsf says about it. *)
module Source : sig
  type t

  (** A source the design has the text of, e.g. Verilog it generated. [Project.emit]
      writes it into the project directory and the .qsf names it. [name] may carry a
      directory, e.g. ["ip/uart.v"]. *)
  val generated : name:string -> contents:string -> t

  (** A source on disk. [Project.emit] copies it into the project directory and the .qsf
      names the copy, so the project holds everything Quartus reads.

      The path is resolved when the emitting program runs, so it is absolute or relative
      to that program's working directory. [name] is where the copy lands relative to the
      project directory, and defaults to the basename.

      Copying rather than pointing at the original is what makes this work under WSL: a
      Windows Quartus cannot read a path on the Linux side of the filesystem, and it is
      the fitter that resolves a path in the .qsf, not this library. *)
  val file : ?name:string -> string -> t

  (** A file copied into the project directory without the .qsf naming it: the .v, .mif or
      .sdc that a .qip lists and Quartus reads through the .qip. Listing such a file as a
      source as well compiles its entity twice.

      TODO: no .qip has been through this. A .qip names the files it lists by paths
      relative to itself, so whether a copy of one resolves them depends on [name] keeping
      that layout, and nothing has compiled a design to check it. *)
  val copy_only : ?name:string -> string -> t

  (** A directory for Quartus to search, as a SEARCH_PATH assignment. This is how a set of
      Verilog headers, or an encrypted core delivered as a tree, reaches a compile without
      being copied. Quartus resolves it, so the directory has to be one the Quartus
      process can read: under WSL with a Windows install, a path below [/mnt/].

      TODO: no compile has read a file through a SEARCH_PATH here. Whether a Windows
      Quartus resolves one pointing outside the project directory is untested. *)
  val directory : string -> t

  (** What this source contributes to the project. [Make] contributes it while the design
      elaborates; this is here for a design that wants the files without the
      instantiation. *)
  val to_build_inputs : t -> Build_inputs.t
end

module Make (X : sig
    (** The name of the module in the source file, as Verilog or VHDL spells it. *)
    val entity : string

    (** Every file and directory the entity needs. May be empty, for a module already in
        the project by some other route. *)
    val sources : Source.t list

    module I : Interface.S
    module O : Interface.S
  end) : sig
  (** Instantiates [entity], and contributes every source to the project.

      In a flattening scope, calls [simulation_model] on the inputs instead of
      instantiating, and raises naming [entity] if there is none.

      [instance] names the instance in the generated Verilog, which is what a fitter
      message and a node name in the .qsf refer to. [parameters] are the module's
      parameters or generics, as [Parameter.Int], [String] or [Real]. *)
  val create
    :  ?instance:string
    -> ?parameters:Parameter.t list
    -> ?simulation_model:(Signal.t X.I.t -> Signal.t X.O.t)
    -> Scope.t
    -> Signal.t X.I.t
    -> Signal.t X.O.t
end
