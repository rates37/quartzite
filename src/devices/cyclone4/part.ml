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

(* The capacity figures are the totals a fit report for the part prints. Taken
   from a test compile of the DE2-115 board_tour, which listed 274 / 114,480
   logic elements, 108 / 529 pins, 0 / 532 multiplier elements and 0 / 4 PLLs. *)
let ep4ce115 =
  { name = "EP4CE115"
  ; block_ram_blocks = 432
  ; logic_elements = 114_480
  ; multiplier_elements = 532
  ; plls = 4
  ; jtag_idcode = 0x020F70DD
  }
;;
