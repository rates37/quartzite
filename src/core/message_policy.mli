open! Core

(** What a project does with each thing Quartus reported about a compile.

    A compile that emits an unexpected warning should fail.

    {2 The parts}

    [fail_at] is the severity floor. A message at or above it whose code no rule names
    fails the build. [Warning] is the default and the strictest setting.
    [Critical_warning] prints plain warnings and fails on the rest.

    A rule names one code and overrides the floor for it:

    - [allow] prints the message with its reason and does not fail.
    - [ignore_] drops the message.
    - [error] fails the build on it whatever its severity, so even an [Info] can fail a
        compile.

    Every rule carries [because], and every front end prints it beside the message it
    matched.

    {2 How a build assembles one}

    [Project.main] combines three: [always_allowed], then the board's
    [Board_intf.Without_pins.message_policy], then the design's. *)

module Action : sig
  type t =
    | Allow (** Print the message and its reason. Do not fail. *)
    | Ignore (** Print nothing. *)
    | Error (** Fail, regardless of the message's severity. *)
  [@@deriving sexp, compare, equal]
end

type rule =
  { code : int
  ; action : Action.t
  ; because : string
  }
[@@deriving sexp, compare, equal]

(** [fail_at] of [None] means [default_fail_at]. *)
type t =
  { fail_at : Quartus_message.severity option [@sexp.option]
  ; rules : rule list
  }
[@@deriving sexp, compare, equal]

(** [Warning]: every warning fails the build unless a rule says otherwise. *)
val default_fail_at : Quartus_message.severity

(** No rules and no floor of its own. The identity of [combine]. *)
val empty : t

val create : ?fail_at:Quartus_message.severity -> rule list -> t
val allow : int -> because:string -> rule
val ignore_ : int -> because:string -> rule
val error : int -> because:string -> rule

(** One [allow] rule per code, all with the same reason. *)
val allow_codes : int list -> because:string -> t

(** [combine a b] applies both sets of rules, with [b]'s winning if they name the same
    code, and takes [b]'s [fail_at] if it has one. *)
val combine : t -> t -> t

(** [combine] folded left over the list so that later policies win. *)
val combine_all : t list -> t

(** The codes any compile driven by this library emits, whatever the board and whatever the
    design. [Project.main] combines this in. *)
val always_allowed : t

(** What [t] says about one message. [Failed] is a message at or above [fail_at] that no rule
    named, and [Promoted] one an [Error] rule failed. [Reported] is below the floor: printed,
    not fatal. *)
type decision =
  | Ignored of string
  | Allowed of string
  | Promoted of string
  | Failed
  | Reported
[@@deriving sexp_of, compare, equal]

val decide : t -> Quartus_message.t -> decision

(** The line to print for one message, with the reason of any rule that matched appended.
    [None] for a message an [ignore_] rule dropped, and for an informational message no rule
    named since a compile run emits hundreds. *)
val describe : t -> Quartus_message.t -> string option

(** [describe] over a list. *)
val describe_all : t -> Quartus_message.t list -> string list

(** The messages that fail the build, each with the reason of the [Error] rule that failed it
    where a rule did. [Report.assert_messages_allowed] is this with a raise on top. *)
val violations : t -> Quartus_message.t list -> (Quartus_message.t * string option) list
