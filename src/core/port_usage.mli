open! Base
open Hardcaml

(** Which bits of a circuit's ports matter. Found by walking the elaborated circuit.

    [Rtl_generator] uses this to leave the pins a design does not use off the top level.
    An input bit that no output depends on gets no pin. Neither does a header pin whose
    output enable is a constant 0 and whose level nothing reads.

    Both functions work bit by bit through wires, [select] and [concat], which is where
    a design reaches one switch of a bus or one pin of a header. [read_bits] also works
    bit by bit through the bitwise operations and the cases of a mux, which is how the
    key polarity is applied. Any other operation counts as reading every bit of its
    operands, so the result errs on the side of keeping a pin. *)

(** For each input port of [circuit], in [Circuit.inputs] order, the port name and one
    flag per bit, bit 0 first: whether some output bit depends on it. [Circuit.inputs]
    lists only the inputs some output depends on, so a port with no entry is not read at
    all.

    [ignore_output port bit] leaves an output bit out of the search, for an output the
    caller will not connect, such as the value driven onto a pin whose output enable is
    a constant 0.

    With [database], the search follows an instance into the sub-circuit it names. Without
    it, or for an instance of a module the database does not hold, every input of the
    instance counts as read.

    [on_walk] is called with [circuit] and with each sub-circuit each time the search
    walks it, so a test can count the walks. *)
val read_bits
  :  ?database:Circuit_database.t
  -> ?ignore_output:(string -> int -> bool)
  -> ?on_walk:(Circuit.t -> unit)
  -> Circuit.t
  -> (string * bool array) list

(** The value of each bit of [signal] (bit 0 first) where it is a constant. [None] for a
    bit that depends on anything else. *)
val constant_bits : Signal.t -> bool option array

(** The name of a circuit's input or output port. Raises, naming its uid, for a signal
    with no name. *)
val port_name : Signal.t -> string

(** The output port named [name]. Raises if [circuit] has none. *)
val output_exn : Circuit.t -> string -> Signal.t
