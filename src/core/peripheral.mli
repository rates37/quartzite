(* peripheral.mli *)
open! Base
open Hardcaml

(** A peripheral bundles its interface together with the pins and timing constraints it
    needs, so turning one on can't leave its pin assignments out of the .qsf.

    [S] seals [I] and [O] to [Interface.S], which hides their record fields, so don't
    ascribe a concrete peripheral with [:]. Define it transparently and check it
    separately with [module _ : Peripheral.S = Vga], which enforces the contract without
    hiding anything.

    {2 Port names}

    A peripheral names its own RTL ports, and they have to match the [port] values in
    [pin_groups]: [Constraints] assigns pins by name. Quartus drops an assignment to a
    port that does not exist. Core adds nothing to the names, so either call the record
    fields what the pins are called, or put [\[@rtlprefix\]] on the nested field:

    {[
      module I = struct
        type 'a t = { vga : 'a Vga.I.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
      end
    ]}

    A nested interface without one flattens to bare field names, which collide as soon as
    two peripherals both have a [clock]. The prefix belongs next to the interface it
    applies to rather than in a separate field, where it would be a second statement of
    the same fact with nothing keeping the two in step. The "Verilog ports and the
    .qsf targets are the same set" check in [Board_tests] compares the generated ports
    against the generated assignments, so a name that does not line up fails there for
    every board. *)

module type S = sig
  (** Signals from the board into the user design. *)
  module I : Interface.S

  (** Signals from the user design out to the board. *)
  module O : Interface.S

  (** The pin assignments this peripheral needs, in named groups.

      Groups exist so the generated .qsf stays readable without anything in core knowing
      what a peripheral is called. A single peripheral gives one group; a board bundling
      several gives one per part. *)
  val pin_groups : (string * Pin.t list) list

  (** The timing constraints this peripheral needs. [Constraints] merges them with the
      board's and sorts the result, so a peripheral does not have to know where its
      constraints land in the file.

      Every peripheral is [Peripheral.None] so far, so in practice the list has always
      been empty. *)
  val sdc_constraints : Sdc.t list
end

(** A peripheral the board doesn't have: no ports, no pins, no constraints. Built on
    [Interface.Empty], which adds zero ports to whatever interface contains it. *)
module None : S
