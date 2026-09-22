open! Core

module Action : sig
  type t =
    | Allow
    | Ignore
    | Error
  [@@deriving sexp, compare, equal]
end

type rule =
  { code : int
  ; action : Action.t
  ; because : string
  }
[@@deriving sexp, compare, equal]

type t =
  { fail_at : Quartus_message.severity option [@sexp.option]
  ; rules : rule list
  }
[@@deriving sexp, compare, equal]

val default_fail_at : Quartus_message.severity
val empty : t
val create : ?fail_at:Quartus_message.severity -> rule list -> t
val allow : int -> because:string -> rule
val ignore_ : int -> because:string -> rule
val error : int -> because:string -> rule
val allow_codes : int list -> because:string -> t
val combine : t -> t -> t
val combine_all : t list -> t
val always_allowed : t

type decision =
  | Ignored of string
  | Allowed of string
  | Promoted of string
  | Failed
  | Reported
[@@deriving sexp_of, compare, equal]

val decide : t -> Quartus_message.t -> decision
val describe : t -> Quartus_message.t -> string option
val describe_all : t -> Quartus_message.t list -> string list
val violations : t -> Quartus_message.t list -> (Quartus_message.t * string option) list
