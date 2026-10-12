open! Core
open Quartzite

(** The output of [quartzite import-qsf]: a board's [pins.ml], from the pin assignments in a
    .qsf. *)

(** Writes an OCaml [pins.ml] holding every pin in [qsf]: one [let] per port, with
    [Pin.bus] for an indexed port and [Pin.scalar] otherwise, and the I/O standard the file
    gives. A bus is sorted by index. A bus whose bits change I/O standard or skip an index
    becomes several [Pin.bus] calls joined with [List.concat].

    The ports are not grouped into [switches], [leds] and the rest, since a .qsf uses the
    vendor's names. A [TODO] at the top of the output says to group them. [groups] has one
    group per port, so the output compiles as written. [source] is the file name the header
    gives. *)
val to_ocaml : source:string -> Qsf.t -> string

(** Counts the pins [qsf] assigns and the lines of each kind it ignored, so a file read
    only in part is visible. *)
val summary : source:string -> Qsf.t -> string
