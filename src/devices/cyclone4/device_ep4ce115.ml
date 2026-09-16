(* device_ep4ce115.ml *)

(** The EP4CE115 in the F29 package, loading from an EPCS64, as found on the DE2-115. *)

include Device.Make (struct
    let part = Part.ep4ce115

    (* The bank map is per package, and F29 is the only EP4CE115 package any board here
       uses. *)
    let pin_banks = Some Banks_ep4ce115f29.pin_banks
    let configuration_device = "EPCS64"
  end)
