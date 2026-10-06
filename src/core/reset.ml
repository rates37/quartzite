open! Base
open Hardcaml
open Signal

(* About 5 µs at 50 MHz. Long enough for the board to settle but short enough to simulate. *)
let power_on_cycles = 256

let power_on ~clock =
  let spec = Reg_spec.create () ~clock in
  let count =
    reg_fb spec ~enable:vdd ~width:8 ~f:(fun c ->
      mux2 (c ==:. power_on_cycles - 1) c (c +:. 1))
  in
  ~:(count ==:. power_on_cycles - 1)
;;

let synchronize ?(stages = 2) (module A : Attribute_intf.S) ~clock ~spec ~locked =
  if stages < 1
  then raise_s [%message "A reset synchroniser needs a stage" ~(stages : int)];
  let not_locked = ~:locked -- "pll_not_locked" in
  let reg_spec = Reg_spec.create () ~clock ~reset:not_locked ~clear:not_locked in
  let released =
    Utilities.register_chain (module A) ~spec:reg_spec ~name:"reset_sync" ~stages vdd
  in
  Domain.create ~clock ~clear:~:released ~spec
;;
