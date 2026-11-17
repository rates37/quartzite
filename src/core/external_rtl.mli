open! Base
open Hardcaml

(** Verilog, VHDL or vendor IP that was not written in Hardcaml, wired into a design and
    into the Quartus project from one declaration.

    An instance and the source file it needs belong together. Adding the instance alone
    fails a few minutes into a compile with "Error (12006): Node instance ... instantiates
    undefined entity". [Make] takes the entity, its ports and its sources, and its [create]
    does both:

    {[
      module Uart = External_rtl.Make (struct
          let entity = "uart_rx"
          let sources = [ External_rtl.Source.file "rtl/uart_rx.v" ]

          module I = Uart_ports.I
          module O = Uart_ports.O
        end)
    ]}

    The names and widths of [I] and [O] are the names and widths of the ports in the source.
    Nothing here can compare the two, so a mismatch comes back as "Error (12003)" from the
    analyser naming the port.

    {2 Simulation}

    Cyclesim has no model of a module that exists only as Verilog. [create] calls
    [simulation_model] in place of the instance whenever the scope flattens, which is the
    scope [Board_sim] builds. With no provided model, it raises and names the entity
    instead of building a circuit whose outputs are zero. *)

(** Where an external module's source is. *)
module Source : sig
  type t

  (** A source the design has the text of, e.g., Verilog it generated. [Project.emit] writes
      it into the project directory and the .qsf names it. [name] may include a directory,
      e.g., ["ip/uart.v"]. *)
  val generated : name:string -> contents:string -> t

  (** A source on disk. [Project.emit] copies it into the project directory and the .qsf
      names the copy, so the project alone holds everything Quartus reads.

      The path is resolved while the emitting program runs, so give an absolute path or one
      relative to that program's working directory. [name] is where the copy lands relative
      to the project directory, and defaults to the basename.

      The copy makes this work under WSL. The fitter resolves the paths in the .qsf,
      and a Windows Quartus cannot read a path on the Linux side of the filesystem. *)
  val file : ?name:string -> string -> t

  (** A file copied into the project directory without an assignment naming it: the .v, .mif
      or .sdc that a .qip lists and Quartus reads through the .qip. Listing such a file as a
      source as well compiles its entity twice.

      A .qip names its files by paths relative to itself, so give each copy a [name] that
      keeps that layout. A Platform Designer .qip with its synthesis/ tree copied this way
      compiles. *)
  val copy_only : ?name:string -> string -> t

  (** A directory for Quartus to search, as a SEARCH_PATH assignment. This brings a set of
      Verilog headers, or an encrypted core delivered as a tree, into a compile without
      copying it. Quartus resolves the path, so the directory has to be one the Quartus
      process can read: under WSL with a Windows install, a path below /mnt/, on the same
      drive as the project.

      The .qsf names an absolute directory by its path relative to the project directory,
      because a Windows Quartus cannot read /mnt/c/... and fails with Error (12006) on each
      entity it should have found there. *)
  val directory : string -> t

  (** What this source contributes to the project. [Make] contributes it during
      elaboration. *)
  val to_build_inputs : t -> Build_inputs.t
end

module Make (X : sig
    (** The module name as per the Verilog or VHDL source. *)
    val entity : string

    (** Every file and directory the entity needs. *)
    val sources : Source.t list

    module I : Interface.S
    module O : Interface.S
  end) : sig
  (** Instantiates [entity] and contributes every source to the project.

      In a flattening scope, calls [simulation_model] on the inputs instead, and raises
      naming [entity] if there is none.

      [instance] names the instance in the generated Verilog, which is the name a fitter
      message and a node in the .qsf use. [parameters] are the module's parameters or
      generics, as [Parameter.Int], [String] or [Real]. *)
  val create
    :  ?instance:string
    -> ?parameters:Parameter.t list
    -> ?simulation_model:(Signal.t X.I.t -> Signal.t X.O.t)
    -> Scope.t
    -> Signal.t X.I.t
    -> Signal.t X.O.t
end
