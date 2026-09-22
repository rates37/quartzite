open! Base
open Hardcaml

module type S = sig
  val primitive : string
  val total_bits : int
  val sector_bits : int list
  val data_bits : int
  val address_bits : int

  module I : sig
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; address : 'a
      ; read : 'a
      ; write : 'a
      ; writedata : 'a
      ; erase : 'a
      ; erase_sector : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { readdata : 'a
      ; readdata_valid : 'a
      ; waitrequest : 'a
      ; busy : 'a
      ; illegal_write : 'a
      ; illegal_erase : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
