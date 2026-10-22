open! Base
open Hardcaml

(** Ports a design adds to the top level beyond the board's. For a module the pin wrapper
    instantiates. See [Wrapper_instance].

    Otherwise the core's ports come only from the board's records. A vendor IP with an
    [inout] pin, such as Intel's SDRAM controller, cannot sit inside the core. It sits in
    the wrapper, and the signals between it and the design cross the core's boundary as
    these ports.

    Call [output] and [input] while the design elaborates. [Rtl_generator] adds each to the
    core and checks that every port of the core is either the board's or is declared here. *)

(** A core output named [name] carrying [signal]. Raises if this design already declared
    [name]. *)
val output : string -> Signal.t -> unit

(** A core input named [name], [width] bits wide. Raises if this design already declared
    [name]. *)
val input : string -> int -> Signal.t

(** A declared port: its name, its width, and the signal it carries if it is an output. *)
type declared =
  { name : string
  ; width : int
  ; output : Signal.t option (** [Some] for an output, with the signal it carries. *)
  }

(** {1 For [Rtl_generator]} *)

(** Runs [f] and returns its result and the ports it declared in order. Declaring a port
    outside [collect] raises, since nothing would add it to a core. *)
val collect : (unit -> 'a) -> 'a * declared list
