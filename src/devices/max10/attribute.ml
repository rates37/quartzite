(* attribute.ml *)

(** Quartus synthesis attributes for MAX 10. *)

include Quartzite.Attribute_intf.Make (struct
    let block_ram = Quartzite.Block_ram.M9k
  end)
