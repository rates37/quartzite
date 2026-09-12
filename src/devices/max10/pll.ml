(* pll.ml *)

(** MAX 10's PLL, via the altpll megafunction. *)

include Quartzite.Pll_intf.Make (struct
    let family = Quartzite.Family.Max_10
  end)
