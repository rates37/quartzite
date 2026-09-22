open! Base
open Hardcaml

module type S = sig
  val keep : bool -> Rtl_attribute.t
  val preserve : bool -> Rtl_attribute.t
  val noprune : bool -> Rtl_attribute.t
  val dont_merge : bool -> Rtl_attribute.t
  val maxfan : int -> Rtl_attribute.t
  val useioff : bool -> Rtl_attribute.t
  val direct_enable : bool -> Rtl_attribute.t
  val altera_attribute : string -> Rtl_attribute.t
  val custom : string -> string -> Rtl_attribute.t

  module Ram_style : sig
    val block : Rtl_attribute.t
    val mlab : Rtl_attribute.t
    val logic : Rtl_attribute.t
    val no_rw_check : Rtl_attribute.t
    val block_no_rw_check : Rtl_attribute.t
  end

  module Rom_style : sig
    val block : Rtl_attribute.t
    val mlab : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end

  module Fsm_encoding : sig
    val one_hot : Rtl_attribute.t
    val gray : Rtl_attribute.t
    val sequential : Rtl_attribute.t
    val johnson : Rtl_attribute.t
    val user : Rtl_attribute.t
    val auto : Rtl_attribute.t
  end

  module Mult_style : sig
    val dsp : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end

  val apply : Rtl_attribute.t list -> Signal.t -> Signal.t
end
