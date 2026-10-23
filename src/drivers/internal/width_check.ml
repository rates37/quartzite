(* The check a driver makes of an interface a design passes it. E.g., a memory request or a
   pixel colour: every field at the width the driver declares. *)

open! Base
open Hardcaml

module Make (I : Interface.S) = struct
  (* [what] names the interface in the message, e.g., "An SDRAM request". *)
  let check ~what (t : Signal.t I.t) =
    let widths = I.map t ~f:Signal.width in
    if not (I.equal Int.equal widths I.port_widths)
    then
      raise_s
        [%message
          (what ^ " has the wrong widths")
            (widths : int I.t)
            ~expected:(I.port_widths : int I.t)]
  ;;
end
