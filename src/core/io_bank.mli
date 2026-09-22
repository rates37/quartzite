open! Base

val vccio_volts : Io_standard.t -> float option
val unknown_vccio : Pin.t list -> Pin.t list
val check : pin_banks:(string * string) list -> Pin.t list -> unit Or_error.t
