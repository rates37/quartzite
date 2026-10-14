open! Base
open Hardcaml

(** Put characters on a board's seven-segment displays. *)

(** Places each list of chars at the display index it is paired with, counting from HEX0,
    and blanks every display that is not covered:

    {[
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 counter
        ; 4, Seven_segment.display_hex ~digits:2 switches
        ]
    ]}

    This displays the counter value on HEX1:HEX0 and the switches value on HEX5:HEX4.

    Raises if an entry runs past the last display. [count] is [num_seven_segment],
    which [Design.Make] brings into scope. *)
val of_alist
  :  (module Comb.S with type t = 'a)
  -> count:int
  -> (int * 'a Seven_segment.t list) list
  -> 'a Seven_segment.t list
