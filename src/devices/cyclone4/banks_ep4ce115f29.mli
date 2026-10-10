open! Base

(** The I/O bank of each signal pin of the EP4CE115 in the F29 package (780-pin FineLine
    BGA).

    tools/extract_banks.ml generates the .ml from a Quartus .pin file and records the file
    and Quartus version in its header. Do not edit the .ml.

    [Device_ep4ce115] passes this to [Board.Make] as [pin_banks] for [Io_bank.check]. *)

(** The location as the .pin file writes it ("Y2", no "PIN_" prefix) and the bank ("1" to
    "8"). *)
val pin_banks : (string * string) list
