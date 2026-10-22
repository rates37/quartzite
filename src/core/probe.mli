open! Core
open Hardcaml

(** In-System Sources and Probes: read internal signals and write control values on a
    running design from the host, without giving the signal an address.

    {[
      (* in the design *)
      let rate = Probe.source scope ~clock ~name:"rate" ~default:(Bits.of_int ~width:8 1) in
      let count = Probe.probe scope ~clock ~name:"count" count in

      (* on the host with the board running *)
      let%bind.Or_error host = Probe.Host.connect toolchain ~dir:"build" () in
      let%bind.Or_error () = Probe.Host.set host "rate" (Bits.of_int ~width:8 16) in
      let%bind.Or_error count = Probe.Host.get host "count" in
    ]}

    Each [probe] and [source] is one [altsource_probe] instance, which doesn't need a
    Platform Designer system. [Jtag_master] is the better choice for anything that is
    read or written often, or that fits a register map: it has one address space and
    moves a 1024-word block in about the time 250 probe reads take. Probes reach a
    signal no register map has, e.g., a state machine's state, with a one-line change.

    {2 Names and the manifest}

    A name identifies a probe or source on both sides. The instance gets a four-character
    [instance_id] hashed from the name, and each probe or source writes an entry under
    [probes/] in the project directory, giving its name, ID, width and kind. [Host.connect]
    reads those entries and checks them against the instances on the board so a host
    reading a board programmed from an older build gets an error.

    {2 Timing}

    A probe samples its signal in the JTAG clock domain, so a multi-bit value that changes
    during the read can return a mix of old and new bits. A source is synchronised to
    [clock] (altsource_probe's enable_metastability), so its value changes on a clock edge
    and all bits change together.

    Has been tested on the DE10-Lite (MAX 10) and the DE2-115 (Cyclone IV E). *)

(** The largest width of one probe or source. *)
val max_width : int

(** {1 The FPGA side} *)

(** Exposes [signal] for reading from the host, and returns it unchanged so it can be
    inserted inline. The probe is kept even if nothing uses the result, and even if
    nothing else reads [signal]. [clock] is the clock of the design's logic around it.

    In a flattened scope (which [Board_sim] builds) there is no instance.

    Raises if [name] is empty or contains anything other than letters, digits, [_] and
    [-], or if the width is above [max_width]. Two probes or sources with one name raise
    when the project is emitted. *)
val probe
  :  ?instance:string
  -> Scope.t
  -> clock:Signal.t
  -> name:string
  -> Signal.t
  -> Signal.t

(** A value the host can write, as wide as [default]. Reads [default] until the host
    writes and again after the board is reprogrammed. Changes on an edge of [clock].

    In a flattened scope it is the constant [default]. Raises as [probe] does. *)
val source
  :  ?instance:string
  -> Scope.t
  -> clock:Signal.t
  -> name:string
  -> default:Bits.t
  -> Signal.t

(** Allows warning 12241, the connectivity warning for each instance's JTAG ports. The
    instance leaves them unconnected and Quartus connects them to the JTAG hub. Combine it
    into the design's policy. *)
val message_policy : Message_policy.t

(** {1 The host side} *)

module Host : sig
  type t

  (** Starts system-console and opens every probe and source in the running design.
      [dir] is the project directory the design was emitted into (which holds the
      manifest).

      Errors if the manifest and the board disagree: an entry with no matching instance,
      different width, or two instances sharing an ID. Rebuilding and reprogramming
      will fix the first two. The third means two names hash to one ID, so you need to
      rename one.

      [cable] picks the cable whose service paths contain it, e.g., ["USB-1"], when
      several boards are attached.

      Takes about 6.5 s, almost all of it system-console starting. *)
  val connect
    :  ?on_output:(string -> unit)
    -> Toolchain.t
    -> dir:string
    -> ?cable:string
    -> unit
    -> t Or_error.t

  (** Closes every instance and ends system-console. *)
  val close : t -> unit

  (** Every probe and source name in sorted order. *)
  val list : t -> string list

  (** Reads a probe, or a source's current value. About 2 ms. *)
  val get : t -> string -> Bits.t Or_error.t

  (** Writes a source. Errors for a probe and for a value whose width differs from the
      source's. *)
  val set : t -> string -> Bits.t -> unit Or_error.t
end

(** {1 Exposed for [Rtl_generator] and for tests} *)

(** Keeps [signal], and so the instance it comes from, in the Verilog of the design being
    elaborated, even if no output depends on it. One bit wide, e.g., an instance's reset
    request. [Jtag_master] uses it, so a master the design only reads through is not
    dropped. Does nothing outside [collect]. *)
val keep : Signal.t -> unit

(** Runs [f] and returns its result and the one-bit output of every probe instance it
    created, and every signal given to [keep]. Hardcaml emits only logic that reaches an output port, and a probe's
    instance doesn't reach an output port, so [Rtl_generator] ties these into an
    output to keep them. *)
val collect : (unit -> 'a) -> 'a * Signal.t list

module Entry : sig
  type kind =
    | Probe
    | Source of { default : string (** Hexadecimal (as Quartus reads it). *) }
  [@@deriving sexp, equal]

  type t =
    { name : string
    ; instance_id : string
    ; width : int
    ; kind : kind
    }
  [@@deriving sexp, equal]
end

(** The four-character [instance_id] for a name. *)
val instance_id : string -> string

(** Reads every entry under <dir>/probes sorted by name. An absent directory has no
    entries. *)
val read_manifest : dir:string -> Entry.t list Or_error.t

(** The instance ID at the end of an issp service path, e.g., "IA0G" from
    ".../(110:9 v0 #1)/issp_1_IA0G". *)
val instance_id_of_service_path : string -> string option

(** Parses a hex value as system-console prints it, e.g., "0x7f5", at [width] bits. *)
val bits_of_hex : width:int -> string -> Bits.t Or_error.t
