open! Base
open! Hardcaml

(** The hardware-in-the-loop harness: what a HIL build adds between the board and the
    design so a host can drive the board's controls and read its outputs over JTAG.

    [Project.emit ~hil:true], and an example's [-hil] flag, wrap the design in [harness].
    The harness holds a [Jtag_master] and a register file:

    {v
      magic      read only    [magic], so a host can tell a HIL build from any other
      layout     read only    the board's counts, see [layout]
      identity   read only    the build, see [harness]
      switches   read/write   what the design reads as the switches
      keys       read/write   what the design reads as the keys, 1 for pressed
      reset      read/write   1 holds the design's clear high. The harness's own
                              registers are not cleared
      leds       read only    what the design drives on the LEDs
      display<n> read only    display n as the design drives it: dp in bit 7, segments
                              a to g in bits 0 to 6, active high
    v}

    {b In a HIL build the physical switches and keys do nothing.} The design reads the
    registers (which the host writes). The LEDs and displays still show what the design
    drives.

    [Board_hardware] is the host side. A production build will have none of this. *)

module Make (B : Board_intf.S) : sig
  module Bus : Avalon.Mm

  (** 0x48494C03, "HIL" and a format version. *)
  val magic : int

  (** The board's switch, key, LED and display counts, one byte each from the low byte
      up. A host compares it with its own board so a HIL build for another board fails
      at connect time. *)
  val layout : int

  (** The register map, with [()] for every signal. This is the list the host uses. *)
  val registers : unit Avalon.Register_file.spec list

  (** Wraps a design in the harness. [identity] (default 0) is the value the identity
      register reads, 32 bits. [Project.emit ~hil:true] sets it to a hash of the project's
      files, so a host can tell whether a board already runs this build. *)
  val harness
    :  ?identity:int
    -> Rtl_generator.Make(B).User_application.create_fn
    -> Rtl_generator.Make(B).User_application.create_fn

  (** [Jtag_master.message_policy]. A HIL build adds these warnings. *)
  val message_policy : Message_policy.t
end
