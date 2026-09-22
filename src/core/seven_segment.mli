open! Base
open Hardcaml

type 'a t =
  { segments : 'a [@bits 7]
  ; dp : 'a
  }
[@@deriving sexp_of, hardcaml]

val none : (module Comb.S with type t = 'a) -> 'a t
val of_hex_nibble : Signal.t -> Signal.t t
val of_pattern : (module Comb.S with type t = 'a) -> string -> 'a t
val to_char : ?active_low:bool -> Bits.t -> char option
val all_blank : (module Comb.S with type t = 'a) -> count:int -> 'a t list
val display_hex : digits:int -> Signal.t -> Signal.t t list
val with_decimal_point : 'a t -> 'a -> 'a t
val decimal_point_is_lit : ?active_low:bool -> Bits.t -> bool
