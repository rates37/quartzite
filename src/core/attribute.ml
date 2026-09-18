(* attribute.ml *)
open! Base
open Hardcaml

module Make (Memory : sig
    val block_ram : Block_ram.t
  end) : Attribute_intf.S = struct
  let bool name value = Rtl_attribute.create name ~value:(Bool value)
  let string name value = Rtl_attribute.create name ~value:(String value)
  let custom = string
  let keep = bool "keep"
  let preserve = bool "preserve"
  let noprune = bool "noprune"
  let dont_merge = bool "dont_merge"
  let maxfan value = Rtl_attribute.create "maxfan" ~value:(Int value)
  let useioff = bool "useioff"
  let direct_enable = bool "direct_enable"
  let altera_attribute = string "altera_attribute"
  let block_ram = Block_ram.to_string Memory.block_ram

  module Ram_style = struct
    let block = string "ramstyle" block_ram
    let mlab = string "ramstyle" "MLAB"
    let logic = string "ramstyle" "logic"
    let no_rw_check = string "ramstyle" "no_rw_check"
    let block_no_rw_check = string "ramstyle" (block_ram ^ ", no_rw_check")
  end

  module Rom_style = struct
    let block = string "romstyle" block_ram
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

  let apply attributes signal = List.fold attributes ~init:signal ~f:Signal.add_attribute
end
