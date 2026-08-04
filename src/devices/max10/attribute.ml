(* attribute.ml *)
open! Base
open Hardcaml

(* Quartus synthesis attributes for MAX 10. *)

let bool name value = Rtl_attribute.create name ~value:(Bool value)
let string name value = Rtl_attribute.create name ~value:(String value)
let keep = bool "keep"
let preserve = bool "preserve"
let noprune = bool "noprune"
let dont_merge = bool "dont_merge"
let maxfan value = Rtl_attribute.create "maxfan" ~value:(Int value)
let useioff = bool "useioff"
let direct_enable = bool "direct_enable"
let altera_attribute = string "altera_attribute"

module Ram_style = struct
  let block = string "ramstyle" (Quartzite.Block_ram.to_string M9k)
  let mlab = string "ramstyle" "MLAB"
  let logic = string "ramstyle" "logic"
end

module Rom_style = struct
  let block = string "romstyle" (Quartzite.Block_ram.to_string M9k)
  let mlab = string "romstyle" "MLAB"
  let logic = string "romstyle" "logic"
end

module Fsm_encoding = struct
  let one_hot = string "syn_encoding" "one-hot"
  let gray = string "syn_encoding" "gray"
  let sequential = string "syn_encoding" "sequential"
  let johnson = string "syn_encoding" "johnson"
  let user = string "syn_encoding" "user"
  let auto = string "syn_encoding" "auto"
end

module Mult_style = struct
  let dsp = string "multstyle" "dsp"
  let logic = string "multstyle" "logic"
end
