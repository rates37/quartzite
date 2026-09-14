(* banks_10m50daf484.mli *)
open! Base

(** Which I/O bank each signal pin of the 10M50 in the F484 package is in.

    Generated from a Quartus .pin file by tools/extract_banks.ml, which the .ml repeats
    along with the file and the Quartus version it came from. Do not edit the .ml.

    [Device_10m50] passes this to [Board.Make] as [pin_banks], where [Io_bank.check]
    reads it. The package is part of it: a 10M50 in a different package has different
    pins, so a board on one needs its own map. *)

(** Location as the .pin file spells it ("A8", no "PIN_" prefix), and bank ("7", or "1A"
    and "1B" where MAX 10 splits bank 1). *)
val pin_banks : (string * string) list
