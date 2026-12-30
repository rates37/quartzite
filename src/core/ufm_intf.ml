open! Base
open Hardcaml

(** User flash memory: on-die non-volatile storage a design can read and rewrite while
    running. Not all devices have it so it's an option on [Device_intf.S].

    It is flash, so note the following rules apply:

    - A write can only turn a 1 bit into a 0. Erasing sets every bit of a sector to 1.
    - Each erase can wear the flash. A MAX 10 is rated for ~10,000 erase and program cycles.
    - [quartzite flash] erases the user flash as well as the configuration flash on a MAX
      10. [quartzite program] leaves both intact.
    - Erases and writes are slow and no other request can be taken while one runs. See
      [create].

    [I] and [O] are concrete records for the same reason as in [Adc_intf.S]. *)

module type S = sig
  (** The megafunction instantiated in the generated RTL. *)
  val primitive : string

  (** The total user flash in bits. *)
  val total_bits : int

  (** The size in bits of each erase sector in address order. The first starts at address
      0 and each follows the one before it. [I.erase] erases one whole sector. *)
  val sector_bits : int list

  (** The width of a data word. *)
  val data_bits : int

  (** The width of a word address. *)
  val address_bits : int

  (** The width of a sector number. *)
  val erase_sector_bits : int

  (** The fastest clock the flash interface runs on. *)
  val max_clock_hz : int

  (** A request is taken on a cycle with [O.ready] and one of [read], [write] or [erase]
      high. With more than one high, [read] is taken before [write], and [write] before
      [erase]. The others are ignored, as is any request while [O.ready] is low. *)
  module I : sig
    type 'a t =
      { address : 'a (** A word address [address_bits] wide, for a read or a write. *)
      ; read : 'a
      ; write : 'a
      ; writedata : 'a (** [data_bits] wide. *)
      ; erase : 'a
      ; erase_sector : 'a
        (** The sector to erase, as an index into [sector_bits]. [erase_sector_bits]
            wide. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { ready : 'a (** Nothing is running so a request now is taken. *)
      ; readdata : 'a (** Valid while [readdata_valid] is high. *)
      ; readdata_valid : 'a (** High for one cycle per read. *)
      ; finished : 'a (** High for one cycle at the end of each write and erase. *)
      ; failed : 'a
        (** High with [finished] when the flash reported a failure. A write fails when
            the word had a 0 where [writedata] has a 1. The word then holds the old value
            ANDed with [writedata]. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  (** Instantiates the user flash. [domain] is the clock [I] and [O] are on, and raises if
      it is faster than [max_clock_hz]. [device] is the FPGA's ordering code, e.g.,
      10M50DAF484C7G.

      On a DE10-Lite at 50 MHz a read takes 19 cycles, a write 95 us and an erase of one
      sector 2.3 ms. A write that fails takes 307 us. Intel notes a maximum of 305 us for
      a write and 350 ms for an erase.

      Clearing [domain] or losing power during an erase or a write is undefined behaviour
      and leaves the words it was changing with undefined contents.

      The configuration flash next to the user flash is not accessible: no addresses read it
      and the megafunction won't write or erase it.

      In a flattened scope the flash is a model with the same rules. It starts erased apart
      from [contents], a list of word addresses and values, e.g., what an earlier run
      saved. Its contents survive a clear. An erase takes one cycle per word of the sector,
      which is shorter than the hardware takes, and a write takes 64 cycles. [contents]
      does nothing outside a simulation. Raises if an address in it is out of range. *)
  val create
    :  ?instance:string
    -> ?contents:(int * int) list
    -> Scope.t
    -> device:string
    -> domain:Domain.t
    -> Signal.t I.t
    -> Signal.t O.t

  (** The warnings a design using [create] adds to a compile. Combine it into the design's
      policy. *)
  val message_policy : Message_policy.t
end
