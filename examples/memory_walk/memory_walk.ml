(* A walk over a memory with a request and response like [Sdram]'s and [Sram]'s: write a
   pattern to every word, read every word back and compare, and do it again with the next
   pass's pattern, for as long as the board runs.

   Each example gives the pattern and shows the result on its own board's LEDs and
   displays. *)

open! Base
open Hardcaml
open Signal

module Make (Memory : sig
    module Request : sig
      type 'a t =
        { valid : 'a
        ; write : 'a
        ; address : 'a
        ; writedata : 'a
        ; byteenable : 'a
        }

      include Interface.S with type 'a t := 'a t
    end

    module Response : sig
      type 'a t =
        { readdata : 'a
        ; readdatavalid : 'a
        ; ready : 'a
        }

      include Interface.S with type 'a t := 'a t
    end
  end) =
struct
  type t =
    { request : Signal.t Memory.Request.t (** To the memory's [create]. *)
    ; failed : Signal.t (** High from the first word that reads back wrong. *)
    ; toggle : Signal.t (** Flips at the end of each pass. *)
    ; pass : Signal.t (** The pass number, 8 bits. *)
    ; address : Signal.t (** The word being written or read. *)
    }

  (* [response] is the memory's, from a [Response.Of_signal.wires] the caller assigns once
     the memory is created, since the memory takes [request]. [pattern] gives the word
     written at an address in a pass. [words] is how much of the memory each pass covers. *)
  let create spec ~words ~pattern ~(response : Signal.t Memory.Response.t) =
    let open Always in
    let address = Variable.reg spec ~width:Memory.Request.port_widths.address in
    let pass = Variable.reg spec ~width:8 in
    let failed = Variable.reg spec ~width:1 in
    let toggle = Variable.reg spec ~width:1 in
    let valid = Variable.wire ~default:gnd in
    let write = Variable.wire ~default:gnd in
    let module State = struct
      type t =
        | Writing
        | Reading
        | Awaiting
      [@@deriving sexp_of, compare, enumerate]
    end
    in
    let state = State_machine.create (module State) spec in
    let last = address.value ==:. words - 1 in
    let expected = pattern ~address:address.value ~pass:pass.value in
    compile
      [ state.switch
          [ ( Writing
            , [ valid <-- vdd
              ; write <-- vdd
              ; when_
                  response.ready
                  [ address <-- address.value +:. 1
                  ; when_ last [ address <--. 0; state.set_next Reading ]
                  ]
              ] )
          ; Reading, [ valid <-- vdd; when_ response.ready [ state.set_next Awaiting ] ]
          ; ( Awaiting
            , [ when_
                  response.readdatavalid
                  [ when_ (response.readdata <>: expected) [ failed <-- vdd ]
                  ; address <-- address.value +:. 1
                  ; state.set_next Reading
                  ; when_
                      last
                      [ address <--. 0
                      ; pass <-- pass.value +:. 1
                      ; toggle <-- ~:(toggle.value)
                      ; state.set_next Writing
                      ]
                  ]
              ] )
          ]
      ];
    { request =
        { Memory.Request.valid = valid.value
        ; write = write.value
        ; address = address.value
        ; writedata = expected
        ; byteenable = ones Memory.Request.port_widths.byteenable
        }
    ; failed = failed.value
    ; toggle = toggle.value
    ; pass = pass.value
    ; address = address.value
    }
  ;;
end
