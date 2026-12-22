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
        let (_ : [ `Programmed | `Already_running ]) =
          Board.Hardware.program board ~sof |> ok_exn
        in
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
    - [reset] holds the clear for the two register writes it makes, about 6 ms, where
      [Board_sim] holds it for [Rtl_generator.power_on_reset_cycles].
    - Every function except [create] and [program] raises on a JTAG error, the way a
      failed assertion would.
    - [leds] and [displays] share a single read of the harness's LED and display 
      registers over JTAG. The values stay until the next call that changes an input or
      lets time pass: [set_switch], [set_switches], [press], [release], [reset], [elapse],
      [program] and [close]. Two observations with nothing between them return the same
      values, where on [Board_sim] no cycles pass between them either. *)

module Make (_ : Board_intf.S) : sig
  include Board_intf.Runtime

  (** Finds the board on the JTAG chain by [B.Device.jtag_idcode], on [cable] if given.
      Errors when no such board is attached so a test can skip. *)
  val create : ?cable:string -> Toolchain.t -> unit -> t Or_error.t

  (** Programs [sof], a HIL build, and connects to its harness. Errors if the bitstream
      has no harness, or one built for a board with a different layout or an older
      register map. Sets every switch down, every key released and the reset register
      low.

      With [identity] the value [Project.emit_hil] returned for [sof], it first connects
      to what the board runs. If that is a HIL build for this board whose identity
      register reads [identity], it does not program, and returns [`Already_running]. The
      switches, keys and reset register are set as after programming. *)
  val program
    :  ?identity:int
    -> t
    -> sof:string
    -> [ `Programmed | `Already_running ] Or_error.t

  (** Disconnects, but the board keeps running. *)
  val close : t -> unit

  module For_testing : sig
    (** A board connected to a stand-in for the JTAG master, for a test of the host side
        with no board. [read_words ~address ~words] reads [words] consecutive 32-bit words
        of the harness's register file, and [write_word ~address] writes one. Addresses
        are byte addresses into [Hil.registers]. [program] on the result errors. *)
    val of_functions
      :  read_words:(address:int -> words:int -> int array Or_error.t)
      -> write_word:(address:int -> int -> unit Or_error.t)
      -> t
  end
end
