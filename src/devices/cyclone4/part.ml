open! Base

type t =
  { name : string
  ; block_ram_blocks : int
  ; logic_elements : int
  ; multiplier_elements : int
  ; plls : int
  ; jtag_idcode : int
  }
[@@deriving sexp_of, compare, equal]

let ep4ce115 =
  { name = "EP4CE115"
  ; block_ram_blocks = 432
  ; logic_elements = 114_480
  ; multiplier_elements = 532
  ; plls = 4
  ; jtag_idcode = 0x020F70DD
  }
;;
