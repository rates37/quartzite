(* pll.ml *)

(** Cyclone IV E's PLL, via the altpll megafunction. *)

include Quartzite.Pll.Make (struct
    let family = Quartzite.Family.Cyclone_iv_e

    module Attribute = Attribute
  end)
