(* displays.ml *)
open! Base
open Hardcaml

let of_alist (type a) (module Comb : Comb.S with type t = a) ~count entries =
  let placed = Array.of_list (Seven_segment.all_blank (module Comb) ~count) in
  List.iter entries ~f:(fun (index, glyphs) ->
    let length = List.length glyphs in
    if index < 0 || index + length > count
    then
      raise_s
        [%message
          "Display index is off the end of this board"
            ~(index : int)
            ~glyphs:(length : int)
            ~board_has:(count : int)
            ~hint:"indices count from HEX0, and [count] is the board's num_seven_segment"];
    List.iteri glyphs ~f:(fun offset glyph -> placed.(index + offset) <- glyph));
  Array.to_list placed
;;
