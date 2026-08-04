(* peripheral.mli *)
open! Base
open Hardcaml

(** A peripheral bundles its interface together with the pins and timing constraints it
    needs, so turning one on can't leave its pin assignments out of the .qsf.

    Note that [S] seals [I] and [O] to [Interface.S], which hides their record fields. So
    don't ascribe a concrete peripheral with [:]. Define it transparently and check it
    separately with [module _ : Peripheral.S = Vga], which enforces the contract without
    hiding anything. *)

module type S = sig
  (** Signals from the board into the user design. *)
  module I : Interface.S

  (** Signals from the user design out to the board. *)
  module O : Interface.S

  (** RTL port name prefix applied to the whole interface, e.g. "vga_". A bundle of
      several peripherals usually leaves this empty and lets each part carry its own.

      TODO: this should agree with the port names in [pin_groups], but nothing checks it.
      Such a check needs a peripheral that actually has pins, and every peripheral is
      [Peripheral.None] so far. Worth adding alongside the first real one. *)
  val prefix : string

  (** The pin assignments this peripheral needs, in named groups.

      Groups exist so the generated .qsf stays readable without anything in core knowing
      what a peripheral is called. A single peripheral gives one group; a board bundling
      several gives one per part. *)
  val pin_groups : (string * Pin.t list) list

  (** Extra timing constraints to append to the generated .sdc. [Constraints] does collect
      these, but every peripheral is [Peripheral.None] so far, so in practice the list has
      always been empty. *)
  val sdc_constraints : string list
end

(** A peripheral the board doesn't have: no ports, no pins, no constraints. Built on
    [Interface.Empty], which adds zero ports to whatever interface contains it. *)
module None : S
