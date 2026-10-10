open! Base

(** The I/O bank of each signal pin of the 10M50 in the F484 package.

    tools/extract_banks.ml generates the .ml from a Quartus .pin file and records the file
    and Quartus version in its header. Do not edit the .ml directly.

    [Device_10m50] passes this to [Board.Make] as [pin_banks] for [Io_bank.check]. The map
    is per package: a 10M50 in another package has different pins and needs its own map. *)

(** The location as the .pin file writes it ("A8", no "PIN_" prefix) and the bank ("7", or
    "1A" and "1B" where MAX 10 splits bank 1). *)
val pin_banks : (string * string) list
