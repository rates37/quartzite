(* banks_ep4ce115f29.mli *)
open! Base

(** Which I/O bank each signal pin of the EP4CE115 in the F29 (780-pin FineLine BGA)
    package is in.

    Generated from a Quartus .pin file by tools/extract_banks.ml, which the .ml repeats
    along with the file and the Quartus version it came from. Do not edit the .ml.

    [Device_ep4ce115] passes this to [Board.Make] as [pin_banks], where [Io_bank.check]
    reads it. *)

(** Location as the .pin file spells it ("Y2", no "PIN_" prefix), and bank ("1" to
    "8"). *)
val pin_banks : (string * string) list
