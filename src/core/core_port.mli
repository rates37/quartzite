open! Base
open Hardcaml

(** Ports a design adds to the top level beyond the board's. For a module the pin wrapper
    instantiates. See [Wrapper_instance].

    The core's ports otherwise come only from the board's records. A vendor IP whose pins
    include an [inout], (like the Intel SDRAM controller IP), cannot sit inside the core,
    so it sits in the wrapper, and the signals between it and the design cross the core's
    boundary as these ports.

    Call [output] and [input] while the design elaborates. [Rtl_generator] adds each to the
    core and checks that every port of the core is either the board's or is declared here. *)

(** A core output named [name] carrying [signal]. Raises if [name] was already declared before
    in this design. *)
val output : string -> Signal.t -> unit

(** A core input named [name] that is [width] bits wide. Raises if [name] was already declared
    before in this design. *)
val input : string -> int -> Signal.t

(** The ports declared as name, width, and whether it is an output. *)
type declared =
  { name : string
  ; width : int
  ; output : Signal.t option (** [Some] for an output, with the signal it carries. *)
  }

(** {1 For [Rtl_generator]} *)

(** Runs [f] and returns its result and the ports it declared in order. Ports declared
    outside [collect] raise since nothing would add them to a core. *)
val collect : (unit -> 'a) -> 'a * declared list
