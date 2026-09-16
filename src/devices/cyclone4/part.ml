(* part.ml *)
open! Base

type t =
  { name : string
  ; block_ram_blocks : int
  ; jtag_idcode : int
  }
[@@deriving sexp_of, compare, equal]

let ep4ce115 = { name = "EP4CE115"; block_ram_blocks = 432; jtag_idcode = 0x020F70DD }
