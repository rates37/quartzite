(* reset.ml *)
open! Base
open Hardcaml
open Signal

(* 256 cycles is about 5us at 50MHz. Long enough that nothing is still settling, short
   enough that a simulation can clock through it. *)
let power_on_cycles = 256

let power_on ~clock =
  let spec = Reg_spec.create () ~clock in
  let count =
    reg_fb spec ~enable:vdd ~width:8 ~f:(fun c ->
      mux2 (c ==:. power_on_cycles - 1) c (c +:. 1))
  in
  ~:(count ==:. power_on_cycles - 1)
;;

let synchronize ?(stages = 2) (module A : Attribute_intf.S) ~clock ~locked =
  if stages < 1
  then raise_s [%message "A reset synchroniser needs a stage" ~(stages : int)];
  (* The chain resets asynchronously to 0 while [locked] is low, which is the half that
     has to work with no clock running, and shifts a 1 through on [clock] once it is high,
     which is the half that releases every register on the same edge.

     The synchronous clear says the same thing a second time and is there for Cyclesim,
     which applies a reset value at time zero and does not model an asynchronous reset as
     a level. Without it a simulated design comes out of reset two cycles in regardless of
     [locked], which is the one behaviour this function exists to get right. In hardware
     the clear is redundant: both force the register to zero. *)
  let not_locked = ~:locked -- "pll_not_locked" in
  let spec = Reg_spec.create () ~clock ~reset:not_locked ~clear:not_locked in
  let attributes = A.[ preserve true; dont_merge true ] in
  let released =
    List.init stages ~f:Fn.id
    |> List.fold ~init:vdd ~f:(fun previous stage ->
      A.apply attributes (reg spec previous -- Printf.sprintf "reset_sync_%d" stage))
  in
  ~:released
;;
