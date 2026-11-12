open! Base

type t =
  | M512
  | M4k
  | M9k
  | M10k
  | M20k
  | M144k
[@@deriving sexp_of, compare, equal, enumerate]

let to_string = function
  | M512 -> "M512"
  | M4k -> "M4K"
  | M9k -> "M9K"
  | M10k -> "M10K"
  | M20k -> "M20K"
  | M144k -> "M144K"
;;

let bits = function
  | M512 -> 512
  | M4k -> 4096
  | M9k -> 9216
  | M10k -> 10240
  | M20k -> 20480
  | M144k -> 147456
;;

(* The port-width tables from the device handbooks, keeping each family's parity modes (x9,
   x18, x36) and dropping the plain power-of-two mode that reaches the same depth.

   The [M9k] and [M10k] rows match the fitter's block count, the M10K on a 5CSEMA5 across
   18 memory shapes. The M10K is 5 bits wide at depth 2048: Quartus places a 5 by 2048
   memory in one block.

   TODO: the [M512], [M4k], [M20k] and [M144k] rows come from the device handbooks, not from
   Quartus compiles. *)
let configurations = function
  | M512 -> [ 18, 32; 9, 64; 4, 128; 2, 256; 1, 512 ]
  | M4k -> [ 36, 128; 18, 256; 9, 512; 4, 1024; 2, 2048; 1, 4096 ]
  | M9k -> [ 36, 256; 18, 512; 9, 1024; 4, 2048; 2, 4096; 1, 8192 ]
  | M10k -> [ 40, 256; 20, 512; 10, 1024; 5, 2048; 2, 4096; 1, 8192 ]
  | M20k -> [ 40, 512; 20, 1024; 10, 2048; 5, 4096; 2, 8192; 1, 16384 ]
  | M144k -> [ 72, 2048; 36, 4096; 18, 8192; 9, 16384 ]
;;
