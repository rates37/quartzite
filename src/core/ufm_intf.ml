open! Base
open Hardcaml

(** User flash memory: on-die non-volatile storage a design can read and rewrite while
    running. Not all devices have it so [Device_intf.S] holds it as an option.

    [I] and [O] are concrete records for the same reason as in [Adc_intf.S].

    TODO: only the interface exists. [Max10.Ufm.create] raises. The geometry comes from
    the Quartus IP definition, see [Max10.Part]. *)

module type S = sig
  (** The megafunction instantiated in the generated RTL. *)
  val primitive : string

  (** The total user flash in bits. *)
  val total_bits : int

  (** The size in bits of each erase sector in address order. Erasing works on whole
      sectors only. *)
  val sector_bits : int list

  (** The width of a data word. *)
  val data_bits : int

  (** The width of a word address. *)
  val address_bits : int

  module I : sig
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; address : 'a (** A word address [address_bits] wide. *)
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
      ; waitrequest : 'a (** Hold the request steady while this is high. *)
      ; busy : 'a (** High during an erase or write. *)
      ; illegal_write : 'a
        (** A write targeted a sector locked by the project settings. *)
      ; illegal_erase : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  (** Raises on every device. The MAX 10's, the only implementation, is not written yet,
      and raises naming the part. *)
  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
