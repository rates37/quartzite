(* ufm.ml *)
open! Base
open Hardcaml

(* MAX 10 user flash memory, via the altera_onchip_flash megafunction.

   Sector geometry differs between parts, so this is a functor over [Part.t] rather than
   one fixed module. [Part] says where the numbers come from. *)

let primitive = "altera_onchip_flash"
let data_bits = 32

(* Quartus' IP counts UFM in pages, and a page is 32 words. *)
let words_per_page = 32

module Make (P : sig
    val part : Part.t
  end) =
struct
  let primitive = primitive
  let data_bits = data_bits

  let sector_bits =
    List.map P.part.ufm_sector_pages ~f:(fun pages -> pages * words_per_page * data_bits)
  ;;

  let total_bits = List.fold sector_bits ~init:0 ~f:( + )
  let address_bits = Int.ceil_log2 (total_bits / data_bits)
  let sector_bits_width = Int.max 1 (Int.ceil_log2 (List.length sector_bits))

  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; address : 'a [@bits address_bits]
      ; read : 'a
      ; write : 'a
      ; writedata : 'a [@bits data_bits]
      ; erase : 'a
      ; erase_sector : 'a [@bits sector_bits_width]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { readdata : 'a [@bits data_bits]
      ; readdata_valid : 'a
      ; waitrequest : 'a
      ; busy : 'a
      ; illegal_write : 'a
      ; illegal_erase : 'a
      }
    [@@deriving hardcaml]
  end

  (* Not implemented yet. *)
  let create _scope (_ : Signal.t I.t) : Signal.t O.t =
    raise_s
      [%message "[Max10.Ufm.create] is not implemented yet" ~part:(P.part.name : string)]
  ;;
end
