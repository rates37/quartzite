(* message_policy.mli *)
open! Core

(** What a project does with each thing Quartus said about a compile.

    A compile that emits an unexpected warning should fail, and most of a design's
    warnings are expected. A flat list of allowed codes says that much and no more: it
    cannot separate a code worth printing from one worth hiding, it cannot turn a code
    Quartus calls benign into a build failure, and it has nowhere to record why a code is
    on the list. A policy says all four things.

    {2 The parts}

    [fail_at] is the severity floor. A message at or above it whose code no rule names
    fails the build. [Warning] is the default and is the strict setting. [Critical_warning]
    prints plain warnings and fails on the rest, which is what a design under development
    wants.

    A rule names one code and overrides the floor for it:

    - [allow] prints the message with its reason and does not fail.
    - [ignore_] drops the message entirely.
    - [error] fails the build on it whatever its severity, so an [Info] can fail a
      compile.

    Every rule carries [because], and every front end prints it beside the message it
    matched. A reason that reaches the build log is one that gets re-read when the message
    changes, which the OCaml comment beside an integer never is.

    {2 How a build assembles one}

    [Project.main] combines three: [always_allowed], then the board's
    [Board_intf.Without_pins.message_policy], then the design's. The design's rules come
    last, so a design can promote a code its board allows. *)

module Action : sig
  type t =
    | Allow (** Print the message and its reason. Do not fail. *)
    | Ignore (** Print nothing. *)
    | Error (** Fail, whatever the message's severity. *)
  [@@deriving sexp, compare, equal]
end

type rule =
  { code : int (** e.g. 169177, the AN 447 note *)
  ; action : Action.t
  ; because : string (** Printed beside any message this rule matched. *)
  }
[@@deriving sexp, compare, equal]

(** [fail_at] of [None] means [default_fail_at]. It is an option so that combining a
    policy that says nothing about the floor onto one that set it keeps the floor. *)
type t =
  { fail_at : Quartus_message.severity option [@sexp.option]
  ; rules : rule list
  }
[@@deriving sexp, compare, equal]

(** [Warning]: every warning is a build failure unless a rule says otherwise. *)
val default_fail_at : Quartus_message.severity

(** No rules and no floor of its own. The identity of [combine]. *)
val empty : t

val create : ?fail_at:Quartus_message.severity -> rule list -> t
val allow : int -> because:string -> rule
val ignore_ : int -> because:string -> rule
val error : int -> because:string -> rule

(** One [allow] rule per code, all with the same reason. The shorthand a command-line
    allowlist turns into, where there is nowhere to write a reason per code. *)
val allow_codes : int list -> because:string -> t

(** [combine a b] applies both sets of rules, with [b]'s winning where they name the same
    code, and takes [b]'s [fail_at] when it has one. *)
val combine : t -> t -> t

(** [combine] folded left over the list, so later policies win. *)
val combine_all : t list -> t

(** The codes any compile driven by this library emits, whatever the board and whatever
    the design. [Project.main] combines this in; a caller assembling a policy by hand
    includes it if it wants it. *)
val always_allowed : t

(** What [t] says about one message. [Failed] is a message at or above [fail_at] that no
    rule named, [Promoted] one an [Error] rule failed. [Reported] is below the floor:
    printed, not fatal. *)
type decision =
  | Ignored of string
  | Allowed of string
  | Promoted of string
  | Failed
  | Reported
[@@deriving sexp_of, compare, equal]

val decide : t -> Quartus_message.t -> decision

(** The line to print for one message, with the reason of any rule that matched appended.
    [None] for a message an [ignore_] rule dropped, and for an informational message no
    rule named, since a compile emits hundreds of those. *)
val describe : t -> Quartus_message.t -> string option

(** [describe] over a list, dropping the messages it says nothing about. *)
val describe_all : t -> Quartus_message.t list -> string list

(** The messages that fail the build, each with the reason of the [Error] rule that failed
    it where a rule did. [Report.assert_messages_allowed] is this with a raise on top. *)
val violations : t -> Quartus_message.t list -> (Quartus_message.t * string option) list
