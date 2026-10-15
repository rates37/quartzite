open! Core

(** A running board as a [Board_intf.Runtime], so a test written against [Runtime] can run
    against [Board_sim] and against the real board.

    The board must run a HIL build of the design ([Project.emit ~hil:true]. [Hil] describes
    what that adds. The switches and keys are the harness's registers, which this module
    writes, and the LEDs and displays are read back from it over [Jtag_master].

    {[
      match Board.Hardware.create toolchain () with
      | Error _ -> () (* no board attached: skip *)
      | Ok board ->
        Board.Hardware.program board ~sof |> ok_exn;
        shared_test (module Board.Hardware) board;
        Board.Hardware.close board
    ]}

    {2 Timing}

    A simulation runs exact cycles. Hardware runs the whole time, and [elapse] sleeps.
    Each register access also takes about 3 ms over JTAG. Write a shared test to assert
    on settled state, after an [elapse] long enough for the design to react. Never assert
    on a cycle-exact transition, as JTAG timing may cause test failures.

    {2 What differs from [Board_sim]}

    - [press ?bounce] and [release ?bounce] ignore [bounce].
    - Every function except [create] and [program] raises on a JTAG error, the way a
      failed assertion would.

    Run on the DE10-Lite and the DE2-115. *)

module Make (_ : Board_intf.S) : sig
  include Board_intf.Runtime

  (** Finds the board on the JTAG chain by [B.Device.jtag_idcode], on [cable] if given.
      Errors when no such board is attached so a test can skip. *)
  val create : ?cable:string -> Toolchain.t -> unit -> t Or_error.t

  (** Programs [sof], a HIL build, and connects to its harness. Errors if the bitstream
      has no harness, or one built for a board with a different layout. Sets every switch
      down and every key released. *)
  val program : t -> sof:string -> unit Or_error.t

  (** Disconnects, but the board keeps running. *)
  val close : t -> unit
end
