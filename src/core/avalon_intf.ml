open! Base
open! Hardcaml

(** Signatures for the Avalon interfaces. The implementations are in [avalon.ml]. *)

(** The widths of one Avalon-MM connection. Each must be at least 1 because there is no
    zero width signal in Hardcaml. *)
module type Mm_spec = sig
  (** Width of [address]. Addresses are word addresses: address 1 is the second
      [data_bits]-wide word. Platform Designer converts a master's byte addresses to
      this form for a slave. *)
  val address_bits : int

  (** Width of [writedata] and [readdata]. A multiple of 8 so [byteenable] has one bit per
      byte. *)
  val data_bits : int

  (** Width of [burstcount]. *)
  val burst_bits : int
end

(** One Avalon-MM connection at fixed widths. *)
module type Mm = sig
  module Spec : Mm_spec

  (** The signals a master drives and a slave receives. *)
  module Master_to_slave : sig
    type 'a t =
      { address : 'a
      ; read : 'a
      ; write : 'a
      ; writedata : 'a
      ; byteenable : 'a
      ; burstcount : 'a
      }
    [@@deriving hardcaml]
  end

  (** The signals a slave drives and a master receives.

      While [waitrequest] is high, the slave does not accept the command on
      [Master_to_slave], and the master holds it unchanged. A command is accepted on the
      first cycle [waitrequest] is low.

      [readdatavalid] marks a cycle carrying read data. It can arrive any number of
      cycles after the read was accepted and the master may issue further commands in
      the meantime. Data returns in the order the reads were accepted. *)
  module Slave_to_master : sig
    type 'a t =
      { readdata : 'a
      ; readdatavalid : 'a
      ; waitrequest : 'a
      }
    [@@deriving hardcaml]
  end
end

(** The widths of one Avalon-ST connection. *)
module type St_spec = sig
  (** Width of [data]. *)
  val data_bits : int

  (** Width of [empty], the count of unused symbols in the last beat of a packet. *)
  val empty_bits : int
end

(** One Avalon-ST connection at fixed widths. *)
module type St = sig
  module Spec : St_spec

  (** The signals a source drives. A beat transfers on a cycle with [valid] high and
      the sink's [ready] high. *)
  module Source : sig
    type 'a t =
      { data : 'a
      ; valid : 'a
      ; startofpacket : 'a
      ; endofpacket : 'a
      ; empty : 'a
      }
    [@@deriving hardcaml]
  end

  (** The signal a sink drives. Ready latency is 0: [ready] applies to the same cycle. *)
  module Sink : sig
    type 'a t = { ready : 'a } [@@deriving hardcaml]
  end
end
