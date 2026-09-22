open! Base

module Instance_assignment : sig
  type t =
    { name : string
    ; value : string
    ; to_ : string
    }
  [@@deriving sexp_of, equal]

  val to_qsf_line : t -> string
end

type t [@@deriving sexp_of, equal]

val empty : t
val combine : t -> t -> t
val concat : t list -> t
val verilog_file : string -> t
val qip_file : string -> t
val source_file : string -> t
val search_path : string -> t
val file_to_copy : ?name:string -> string -> t
val mif_file : string -> t
val seed : int -> t
val sdc : Sdc.t list -> t
val global_assignment : name:string -> value:string -> t
val instance_assignment : name:string -> value:string -> to_:string -> t
val virtual_pin : string -> t
val top_level_entity : string -> t
val generated_file : name:string -> contents:string -> t
val assignments : t -> (string * string) list
val qsf_line : name:string -> value:string -> string
val instance_assignments : t -> Instance_assignment.t list
val sdc_constraints : t -> Sdc.t list
val files_to_write : t -> (string * string) list
val files_to_copy : t -> (string * string) list
val top_level_entity_override : t -> string option
val assignment_is_repeatable : string -> bool
val contribute : t -> unit
val collect : (unit -> 'a) -> 'a * t
