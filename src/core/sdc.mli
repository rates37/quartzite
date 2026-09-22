open! Base

module Collection : sig
  type t =
    | Ports of string list
    | Clocks of string list
    | Registers
    | Keepers of string list
    | Cells of string list
    | Raw of string
  [@@deriving sexp_of, equal]

  val to_tcl : t -> string
  val is_empty : t -> bool
end

type t =
  | Create_clock of Clock.t
  | Create_virtual_clock of
      { name : string
      ; period_ns : float
      }
  | Create_generated_clock of
      { name : string
      ; source : Collection.t
      ; target : Collection.t
      ; multiply_by : int option
      ; divide_by : int option
      ; phase_degrees : float option
      ; invert : bool
      }
  | Derive_pll_clocks
  | Derive_clock_uncertainty
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  | Output_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  | False_path of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      }
  | Multicycle of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; setup : int
      ; hold : int
      }
  | Max_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Min_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Asynchronous_clock_groups of string list list
  | Exclusive_clock_groups of string list list
  | Raw of string
[@@deriving sexp_of, equal]

val to_lines : t -> string list

val false_path
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> unit
  -> t

val multicycle
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> setup:int
  -> hold:int
  -> unit
  -> t

val max_delay
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> delay_ns:float
  -> unit
  -> t

val min_delay
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> delay_ns:float
  -> unit
  -> t

val false_path_from_pins : Pin.t list -> t
val false_path_to_pins : Pin.t list -> t
val asynchronous_clock_groups : clocks:Clock.t list -> related:Clock.t list list -> t
val sort : t list -> t list
val group : t -> int
