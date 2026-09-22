open! Base
open Hardcaml

val of_alist
  :  (module Comb.S with type t = 'a)
  -> count:int
  -> (int * 'a Seven_segment.t list) list
  -> 'a Seven_segment.t list
