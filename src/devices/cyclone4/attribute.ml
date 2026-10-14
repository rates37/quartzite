(** Quartus synthesis attributes for Cyclone IV E. *)

include Quartzite.Attribute.Make (struct
    let block_ram = Quartzite.Block_ram.M9k
  end)
