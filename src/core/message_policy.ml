(* message_policy.ml *)
open! Core

module Action = struct
  type t =
    | Allow
    | Ignore
    | Error
  [@@deriving sexp, compare, equal]
end

type rule =
  { code : int
  ; action : Action.t
  ; because : string
  }
[@@deriving sexp, compare, equal]

type t =
  { fail_at : Quartus_message.severity option [@sexp.option]
  ; rules : rule list
  }
[@@deriving sexp, compare, equal]

let default_fail_at : Quartus_message.severity = Warning
let empty = { fail_at = None; rules = [] }
let create ?fail_at rules = { fail_at; rules }
let allow code ~because = { code; action = Allow; because }
let ignore_ code ~because = { code; action = Ignore; because }
let error code ~because = { code; action = Error; because }
let allow_codes codes ~because = create (List.map codes ~f:(allow ~because))

(* A later rule wins, so [combine] appends and [decide] searches from the end. [fail_at]
   is an option for the same reason: a policy that says nothing about the floor must not
   reset one the policy it is combined onto set. *)
let combine a b =
  { fail_at = Option.first_some b.fail_at a.fail_at; rules = a.rules @ b.rules }
;;

let combine_all policies = List.fold policies ~init:empty ~f:combine

let always_allowed =
  create
    [ allow
        292013
        ~because:"LogicLock is a licensed feature and this is Quartus Prime Lite"
    ]
;;

type decision =
  | Ignored of string
  | Allowed of string
  | Promoted of string
  | Failed
  | Reported
[@@deriving sexp_of, compare, equal]

let rule_for t ~code =
  List.fold t.rules ~init:None ~f:(fun found rule ->
    if rule.code = code then Some rule else found)
;;

let decide t (message : Quartus_message.t) =
  match rule_for t ~code:message.code with
  | Some { action = Allow; because; _ } -> Allowed because
  | Some { action = Ignore; because; _ } -> Ignored because
  | Some { action = Error; because; _ } -> Promoted because
  | None ->
    let fail_at = Option.value t.fail_at ~default:default_fail_at in
    if Quartus_message.compare_severity message.severity fail_at >= 0
    then Failed
    else Reported
;;

let describe t message =
  let line = Quartus_message.to_string_hum message in
  match decide t message with
  | Ignored _ -> None
  | Allowed because -> Some (line ^ " (allowed: " ^ because ^ ")")
  | Promoted because -> Some (line ^ " (promoted to an error: " ^ because ^ ")")
  | Failed | Reported ->
    (* An informational message no rule named says nothing anyone reads, and a compile
       produces hundreds of them. *)
    Option.some_if (Quartus_message.compare_severity message.severity Warning >= 0) line
;;

let describe_all t messages = List.filter_map messages ~f:(describe t)

let violations t messages =
  List.filter_map messages ~f:(fun message ->
    match decide t message with
    | Failed -> Some (message, None)
    | Promoted because -> Some (message, Some because)
    | Ignored _ | Allowed _ | Reported -> None)
;;
