(** The 10M50 as on the DE10-Lite. *)

include Device.Make (struct
    let part = Part.m10m50

    (* The bank map is per package. F484 is the only 10M50 package any board here uses. A
       board with different package like 10M50DCF256 would need its own map and device
       module. *)
    let pin_banks = Some Banks_10m50daf484.pin_banks
  end)
