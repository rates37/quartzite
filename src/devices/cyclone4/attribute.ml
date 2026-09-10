(* attribute.ml *)

(** Quartus synthesis attributes for Cyclone IV, whose block RAM is the M9K.

    Identical to the MAX 10 set for now. Applied separately rather than shared with
    that device library so a family that takes a different attribute later only needs
    to change here. *)

include Quartzite.Attribute_intf.Make (struct
    let block_ram = Quartzite.Block_ram.M9k
  end)
