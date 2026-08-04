(* ufm_intf.ml *)
open! Base
open Hardcaml

(** User flash memory: on-die non-volatile storage that a design can read and rewrite
    while it runs. MAX 10 has it, Cyclone IV E doesn't, which is why [Device_intf.S] holds
    this as an option.

    As with [Adc_intf.S], [I] and [O] are concrete records so that a caller holding this
    as a first-class module can actually build and read them.

    TODO: interface only so far. [Max10.Ufm.create] raises, so nothing can use this yet.
    The geometry is real; see [Part] for where it came from. *)

module type S = sig
  (** The megafunction to instantiate in the generated RTL. *)
  val primitive : string

  (** Total user flash, in bits. *)
  val total_bits : int

  (** Size of each erase sector in bits, in address order. You can only erase a whole
      sector at a time. *)
  val sector_bits : int list

  (** Width of a read or write data word. *)
  val data_bits : int

  (** Width of a word address. *)
  val address_bits : int

  module I : sig
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; address : 'a (** [address_bits] wide, in words. *)
      ; read : 'a
      ; write : 'a
      ; writedata : 'a (** [data_bits] wide. *)
      ; erase : 'a (** Pulse high to erase the sector selected by [erase_sector]. *)
      ; erase_sector : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { readdata : 'a
      ; readdata_valid : 'a
      ; waitrequest : 'a (** While this is high, hold the request steady. *)
      ; busy : 'a (** An erase or write is in progress, so reads won't complete. *)
      ; illegal_write : 'a (** Tried to write a sector the project settings lock. *)
      ; illegal_erase : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
