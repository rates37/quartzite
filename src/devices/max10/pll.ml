(* pll.ml *)

(** MAX 10's PLL, via the altpll megafunction. *)

include Quartzite.Pll.Make (struct
    let family = Quartzite.Family.Max_10

    module Attribute = Attribute
  end)
