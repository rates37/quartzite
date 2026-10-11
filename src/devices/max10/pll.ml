(** The MAX 10 PLL (through the altpll megafunction). *)

include Quartzite.Pll.Make (struct
    let family = Quartzite.Family.Max_10

    module Attribute = Attribute
  end)
