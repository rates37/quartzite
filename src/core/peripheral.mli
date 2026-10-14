open! Base
open Hardcaml

(** A peripheral's interface together with its pins and timing constraints. Thus 
    enabling a peripheral always brings its pin assignments into the .qsf.

    [S] seals [I] and [O] to [Interface.S], which hides their record fields. Do not
    ascribe a concrete peripheral with [:]. Define it transparently and check the
    signature separately with [module _ : Peripheral.S = Vga].

    {2 Port names}

    A peripheral names its own RTL ports, and each name must match a [port] in
    [pin_groups]. [Constraints] assigns pins by name, and Quartus drops an assignment to a
    port that does not exist. Core adds no prefix, so either name the record fields after
    the pins or put [\[@rtlprefix\]] on the nested field:

    {[
      module I = struct
        type 'a t = { vga : 'a Vga.I.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
      end
    ]}

    Without a prefix, a nested interface flattens to bare field names, and two
    peripherals that both have a [clock] field collide. The board test "the Verilog
    ports and the .qsf targets are the same set" compares generated ports against
    generated assignments, so a mismatched name fails there. *)

module type S = sig
  (** Signals from the board into the design. *)
  module I : Interface.S

  (** Signals from the design out to the board. *)
  module O : Interface.S

  (** The peripheral's pin assignments in named groups. Each group becomes a clearly 
      labelled section of the .qsf. A single peripheral gives one group, and a board
      bundling several gives one group per peripheral. *)
  val pin_groups : (string * Pin.t list) list

  (** The peripheral's timing constraints. [Constraints] merges them with the board's
      and sorts the result. *)
  val sdc_constraints : Sdc.t list
end

(** No ports, no pins and no constraints, for a board with no peripherals beyond the
    fixed ones. Built on [Interface.Empty]. *)
module None : S
