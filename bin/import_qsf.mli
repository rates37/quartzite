(* import_qsf.mli *)
open! Core
open Quartzite

(** What [quartzite import-qsf] prints: a board's [pins.ml], written from the pin
    assignments in a [.qsf]. *)

(** An OCaml [pins.ml] holding every pin in [qsf]: one [let] per port, [Pin.bus] where
    the port is indexed and [Pin.scalar] where it is not, each with the I/O standard the
    file gives it. A bus is sorted by index. A bus whose bits change I/O standard, or skip
    an index, is several [Pin.bus] calls joined with [List.concat].

    The ports are not grouped into [switches], [leds] and the rest, since the names in a
    [.qsf] are the vendor's. A [TODO] at the top of the output says to group them.
    [groups] names one group per port, so the output compiles as written. [source] is
    the file name the header gives. *)
val to_ocaml : source:string -> Qsf.t -> string

(** How many pins [qsf] assigns, and how many lines of each kind it ignored, so a file
    read only in part is visible. *)
val summary : source:string -> Qsf.t -> string
