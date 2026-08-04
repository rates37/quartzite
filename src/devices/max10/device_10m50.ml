(* device_10m50.ml *)

(** The 10M50, as found on the DE10-Lite. *)

include Device.Make (struct
    let part = Part.m10m50
  end)
