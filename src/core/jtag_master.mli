open! Core
open Hardcaml

(** Host read and write access to a design's Avalon-MM address space over the JTAG
    cable that programs the board.

    The FPGA side is Intel's [altera_jtag_avalon_master], instantiated by [Hardware]. It
    needs no CPU and no pins. The host side is system-console, which ships with Quartus.
    [connect] starts one [System_console] session and every access goes through it.

    {[
      module Bus = Avalon.Mm.Make (struct
          let address_bits = 11
          let data_bits = 32
          let burst_bits = 1
        end)

      (* [Design.Make] provides [Jtag_master.On_board] which fills in the board's family
         and device. *)
      module Master = Jtag_master.On_board (Bus)

      (* in the design *)
      let leds, (_ : Signal.t) =
        Master.create scope domain ~slave:(fun m2s ->
          let s2m, written = Registers.create ~clock ~clear ~registers m2s in
          s2m, List.hd_exn written)
      in

      (* on the host *)
      let%bind.Or_error master = Jtag_master.connect toolchain () in
      Jtag_master.write32 master ~address:0x0 0x3FF
    ]}

    {2 Addresses}

    The host uses byte addresses like system-console does. The master emits byte addresses
    as well. [Hardware] drops the low two bits, so the slave receives the word addresses
    that [Avalon] expects: host address 0x4 reaches slave word 1. Note: bits above
    [Bus.Spec.address_bits + 2] are dropped so the address space repeats every
    [4 * 2 ^ address_bits] bytes.

    {2 Speed}

    Measured on a DE10-Lite with Quartus Lite 18.1 under WSL, over the board's USB-Blaster.
    The DE2-115 gives the same figures to within a few percent:

    {v
      connect                             6.5 s   almost all of it system-console starting
      read32                              3.1 ms  per access, averaged over 200
      read_memory  of 1024 words          0.47 to 0.54 s
      write_memory of 1024 words          0.92 s
    v}

    So one session serves thousands of single accesses for the cost of starting it once,
    and a block of 1024 words reads at about 8 KB/s and writes at about 4 KB/s. That is
    enough to load a table or read back a capture buffer, but too slow to stream meaningful
    amounts of data. *)

(** The FPGA side. Compiled and run on the DE10-Lite (MAX 10) and the DE2-115
    (Cyclone IV E) with the same .qsys template. *)
module Hardware (Bus : Avalon.Mm) : sig
  (** The Platform Designer system [create] adds to the project, as the text of a .qsys
      file. Quartus generates its HDL during analysis and synthesis, so the project
      needs no generation step of its own. *)
  val qsys : family:Family.t -> device:string -> clock_hz:int -> string

  (** The entity [create] instantiates, and the base name of the .qsys file. *)
  val entity : string

  (** Instantiates the master in [domain], connects it to the slave that [slave] builds
      from the master's signals, and adds the .qsys to the project.

      [slave] returns the slave's signals and anything else the design needs from inside
      it, e.g., the values a register file wrote. [create] returns that value and the
      master's reset request, which is high while the host asks for a reset
      (system-console's [jtag_debug_reset_system]). Ignore the reset request or OR it
      into a clear.

      The master stays in the design even when nothing it writes reaches a pin, e.g.,
      for a slave the host only reads: [create] keeps it with [Probe.keep].

      Also adds false paths from and to the device's JTAG pins, altera_reserved_tdi,
      altera_reserved_tms and altera_reserved_tdo. The master brings them into the timing
      analysis, which would otherwise report them unconstrained.

      [family] and [device] are the board's ([Board_intf.S.Device.family] and
      [Board_intf.S.device]). Platform Designer needs both.

      In a flattened scope (which [Board_sim] builds) there is no instance. The master
      then issues no commands and the reset request is low.

      Raises if [Bus.Spec.data_bits] is not 32 (the width of the master's data). *)
  val create
    :  ?instance:string
    -> Scope.t
    -> family:Family.t
    -> device:string
    -> Domain.t
    -> slave:(Signal.t Bus.Master_to_slave.t -> Signal.t Bus.Slave_to_master.t * 'a)
    -> 'a * Signal.t
end

(** Allows the warnings the generated master causes in every compile: 10036 and 10230
    from its adapters, and 12241 for its unused ports. Combine it into the design's
    policy. 10036 also covers objects of the design's own that are never read. *)
val message_policy : Message_policy.t

(** {1 The host side} *)

type t

(** Starts system-console and opens the JTAG master in the running design.

    With several masters on the cables, [cable] picks the one whose service path contains
    it, e.g., ["USB-0"]. Errors when no master is found, which means the board is not
    programmed with a design that instantiates [Hardware], or when several are found and
    [cable] does not pick one. *)
val connect
  :  ?on_output:(string -> unit)
  -> Toolchain.t
  -> ?cable:string
  -> unit
  -> t Or_error.t

(** Closes the master and ends system-console. *)
val close : t -> unit

(** The system-console service path of the master, e.g.,
    ["/devices/10M50DA(.|ES)|10M50DC@1#USB-0/(link)/JTAG/(110:132 v1 #0)/phy_0/master"]. *)
val service_path : t -> string

(** Reads one 32-bit word. [address] is a byte address and must be a multiple of 4. *)
val read32 : t -> address:int -> int Or_error.t

(** Writes one 32-bit word, all four bytes enabled. Only the low 32 bits of the value are
    used. *)
val write32 : t -> address:int -> int -> unit Or_error.t

(** Reads [words] consecutive 32-bit words starting at [address]. *)
val read_memory : t -> address:int -> words:int -> int array Or_error.t

(** Writes consecutive 32-bit words starting at [address]. *)
val write_memory : t -> address:int -> int array -> unit Or_error.t

(** Reads the register called [name] from a register file built from [registers] and
    placed at byte address [base] (default 0). The result has the register's width.

    Errors for a [`Write_only] register (which reads as 0). *)
val read_register
  :  ?base:int
  -> t
  -> _ Avalon.Register_file.spec list
  -> string
  -> Bits.t Or_error.t

(** Writes the register called [name]. Errors for a [`Read_only] register, and for a
    value whose width differs from the register's. *)
val write_register
  :  ?base:int
  -> t
  -> _ Avalon.Register_file.spec list
  -> string
  -> Bits.t
  -> unit Or_error.t

(** {1 Exposed so they can be tested} *)

(** The speed grade in an ordering code: its last digit, e.g., ["7"] for 10M50DAF484C7G
    and for EP4CE115F29C7. A generated Platform Designer system names it. *)
val speed_grade : string -> string

(** The byte address of register [name] in a register file at [base]. Raises if no
    register has that name. *)
val register_address : ?base:int -> _ Avalon.Register_file.spec list -> string -> int

(** Picks a service path from those [get_service_paths master] returns. *)
val select_service_path : string list -> cable:string option -> string Or_error.t

(** Parses the reply of master_read_32: hex words separated by spaces. *)
val parse_words : string -> int array Or_error.t
