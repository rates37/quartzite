(* displays.mli *)
open! Base
open Hardcaml

(** Placing glyphs on a board's displays without counting them out.

    A board has a fixed number of 7-seg digits and a design may drive some of them. Writing
    the whole list positionally means you need to pad with blanks and get the order right. *)

(** Places each list of glyphs at the display index it is paired with, counting from HEX0,
    and blanks every display no entry covers:

    {[
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 counter
        ; 4, Seven_segment.display_hex ~digits:2 switches
        ]
    ]}

    puts the counter on HEX1:HEX0 and the switches on HEX5:HEX4, whatever the board's digit
    count is. Later entries take precedence if two entries' ranges overlap.

    Raises if an entry runs off the end of the board, naming the index, the length and the
    board's count. [count] is [num_seven_segment], in scope from [Design.Make]. *)
val of_alist
  :  (module Comb.S with type t = 'a)
  -> count:int
  -> (int * 'a Seven_segment.t list) list
  -> 'a Seven_segment.t list
