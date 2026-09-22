open! Core

type t

module Cable : sig
  module Device : sig
    type t =
      { index : int
      ; idcode : int
      ; name : string
      }
    [@@deriving sexp_of, equal]
  end

  type t =
    { index : int
    ; name : string
    ; devices : Device.t list
    }
  [@@deriving sexp_of, equal]

  val same_part : int -> int -> bool
  val to_string_hum : t -> string
  val select : t list -> jtag_idcode:int -> (t * Device.t) Or_error.t
  val parse : string -> t list
end

val find : ?hint:string -> unit -> t Or_error.t
val root : t -> string
val version : t -> string
val is_windows_install : t -> bool
val nios2_tools_directory : t -> string option
val bin : t -> string -> string
val clear_messages : dir:string -> project:string -> unit

val compile
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

val synthesize
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

val fit
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

val sta
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

val assemble
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

val early_timing_estimate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

val sweep_seeds
  :  ?jobs:int
  -> ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> seeds:int list
  -> (int * Report.t) list Or_error.t

val with_seed : qsf:string -> seed:int -> processors:int -> string

module Clean : sig
  type t =
    { removed : string list
    ; kept : (string * string) list
    }
  [@@deriving sexp_of]

  val to_string_hum : t -> string
end

val clean : dir:string -> all:bool -> force:bool -> Clean.t Or_error.t
val vsim : t -> string Or_error.t

val simulate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> script:string
  -> unit Or_error.t

val archive
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> ?output:string
  -> ?include_output:bool
  -> unit
  -> string Or_error.t

val slowest_fmax_mhz : Report.t -> float option
val check_build_directory : t -> dir:string -> unit Or_error.t

val program
  :  t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit Or_error.t

val cables : t -> Cable.t list Or_error.t
val to_pof : t -> sof:string -> pof:string -> unit Or_error.t

val to_jic
  :  t
  -> sof:string
  -> jic:string
  -> device:string
  -> configuration_device:string
  -> unit Or_error.t

val to_configuration_image
  :  t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> string Or_error.t

val program_flash
  :  ?on_output:(string -> unit)
  -> t
  -> image:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit Or_error.t

val flash_operations : string -> string Or_error.t
