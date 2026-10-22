(* An SPI master in mode 3: SCLK idles high, the master changes its data on the falling
   edge, and both sides sample on the rising edge. The most significant bit goes first.

   It moves one byte per [start]. CS stays low between bytes until a byte is sent with
   [last] high, so a transaction is any number of bytes. This module is private to the
   drivers library. A design reaches SPI through a part driver, e.g., [Adxl345]. *)

open! Base
open Hardcaml
open Signal

module O = struct
  type 'a t =
    { cs_n : 'a
    ; sclk : 'a
    ; mosi : 'a
    }
  [@@deriving sexp_of, hardcaml]
end

type t =
  { ready : Signal.t (** High when [start] is taken. *)
  ; done_ : Signal.t (** High for one cycle when a byte is finished. *)
  ; rx : Signal.t (** The byte received. Valid on [done_]. *)
  }

(* [half_period] is the number of cycles SCLK spends low, and then high, for each bit.
   [gap] is the number of cycles CS stays high after [last], before [ready]. [miso] passes
   through a two-register synchronizer here, so it is read two cycles late, and
   [half_period] must leave room for that. *)
let create spec ~half_period ~gap ~start ~last ~tx ~miso =
  if half_period < 4
  then raise_s [%message "The SPI half period is too short" (half_period : int)];
  (* [Gap] waits for [count] to reach [gap - 1], which a count from 0 never meets for a
     [gap] of 0. *)
  if gap < 1 then raise_s [%message "The SPI gap is at least one cycle" (gap : int)];
  let open Always in
  let count_width = num_bits_to_represent (Int.max half_period gap) in
  let count = Variable.reg spec ~width:count_width in
  let cs = Variable.reg spec ~width:1 in
  (* Inverted at the pin, so SCLK idles high while this register is at its reset value. *)
  let sclk_low = Variable.reg spec ~width:1 in
  let mosi = Variable.reg spec ~width:1 in
  let shift = Variable.reg spec ~width:8 in
  let bit = Variable.reg spec ~width:3 in
  let ending = Variable.reg spec ~width:1 in
  let done_ = Variable.reg spec ~width:1 in
  let miso = pipeline spec ~n:2 miso in
  let module State = struct
    type t =
      | Idle
      | Select
      | Low
      | High
      | Release
      | Gap
    [@@deriving sexp_of, compare, enumerate]
  end
  in
  let state = State_machine.create (module State) spec in
  let counted n = count.value ==:. n - 1 in
  let fall next = [ sclk_low <-- vdd; mosi <-- next; count <--. 0 ] in
  compile
    [ done_ <-- gnd
    ; count <-- count.value +:. 1
    ; state.switch
        [ ( Idle
          , [ when_
                start
                [ shift <-- tx
                ; ending <-- last
                ; bit <--. 0
                ; count <--. 0
                ; (* CS falls half a period before the first SCLK edge. *)
                  if_
                    cs.value
                    (fall (msb tx) @ [ state.set_next Low ])
                    [ cs <-- vdd; state.set_next Select ]
                ]
            ] )
        ; ( Select
          , [ when_ (counted half_period) (fall (msb shift.value) @ [ state.set_next Low ])
            ] )
        ; ( Low
          , [ when_
                (counted half_period)
                [ sclk_low <-- gnd
                ; shift <-- lsbs shift.value @: miso
                ; count <--. 0
                ; state.set_next High
                ]
            ] )
        ; ( High
          , [ when_
                (counted half_period)
                [ bit <-- bit.value +:. 1
                ; count <--. 0
                ; if_
                    (bit.value ==:. 7)
                    [ done_ <-- vdd
                    ; if_ ending.value [ state.set_next Release ] [ state.set_next Idle ]
                    ]
                    (fall (msb shift.value) @ [ state.set_next Low ])
                ]
            ] )
        ; Release, [ cs <-- gnd; count <--. 0; state.set_next Gap ]
        ; Gap, [ when_ (counted gap) [ state.set_next Idle ] ]
        ]
    ];
  ( { ready = state.is Idle; done_ = done_.value; rx = shift.value }
  , { O.cs_n = ~:(cs.value); sclk = ~:(sclk_low.value); mosi = mosi.value } )
;;
