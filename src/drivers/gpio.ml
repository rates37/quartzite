open! Base
open Hardcaml
module Board_pin = Quartzite.Pin

module Make (Config : sig
    val pins : Board_pin.t list
  end) =
struct
  let num_pins = List.length Config.pins

  let pad =
    match
      List.dedup_and_sort
        (List.map Config.pins ~f:(fun pin -> pin.port))
        ~compare:String.compare
    with
    | [ port ] -> port
    | ports ->
      raise_s
        [%message "A GPIO header's pins must share one port name" ~(ports : string list)]
  ;;

  (* Bit [n] of the ports is the [n]th pin, so pin [n] has to be the one the .qsf calls
     [pad\[n\]]. *)
  let () =
    List.iteri Config.pins ~f:(fun position (pin : Board_pin.t) ->
      let index = Option.value pin.index ~default:0 in
      if index <> position
      then
        raise_s
          [%message
            "A GPIO header's pins must be in index order, bit 0 first"
              ~pad
              (position : int)
              ~pin:(Board_pin.name pin : string)])
  ;;

  let input_port = pad ^ "_i"
  let output_port = pad ^ "_o"
  let output_enable_port = pad ^ "_oe"

  module I = struct
    module Pre = struct
      type 'a t = { i : 'a [@bits num_pins] } [@@deriving sexp_of, hardcaml]
    end

    include Pre

    include (
      Interface.Update
        (Pre)
        (struct
          let port_names_and_widths = { Pre.i = input_port, num_pins }
        end) :
          Interface.S with type 'a t := 'a Pre.t)
  end

  module O = struct
    module Pre = struct
      type 'a t =
        { o : 'a [@bits num_pins]
        ; oe : 'a [@bits num_pins]
        }
      [@@deriving sexp_of, hardcaml]
    end

    include Pre

    include (
      Interface.Update
        (Pre)
        (struct
          let port_names_and_widths =
            { Pre.o = output_port, num_pins; oe = output_enable_port, num_pins }
          ;;
        end) :
          Interface.S with type 'a t := 'a Pre.t)
  end

  let pin_groups = [ pad, Config.pins ]

  let sdc_constraints =
    [ Quartzite.Sdc.false_path_from_pins Config.pins
    ; Quartzite.Sdc.false_path_to_pins Config.pins
    ]
  ;;

  let tristate_ports =
    [ { Quartzite.Tristate_wrapper.Port.pad
      ; width = num_pins
      ; input = input_port
      ; output = output_port
      ; output_enable = output_enable_port
      }
    ]
  ;;

  let tristated = O.map O.port_widths ~f:Signal.zero

  module Pin = struct
    type t = int [@@deriving sexp_of, compare, equal]

    let of_index index =
      if index < 0 || index >= num_pins
      then
        raise_s
          [%message
            "No such pin on this header" ~(index : int) ~pad ~available:(num_pins : int)];
      index
    ;;

    let to_index t = t
  end

  let qsf_name pin = Printf.sprintf "%s[%d]" pad pin

  let weak_pull_up pin =
    Quartzite.Build_inputs.contribute
      (Quartzite.Build_inputs.instance_assignment
         ~name:"WEAK_PULL_UP_RESISTOR"
         ~value:"ON"
         ~to_:(qsf_name pin))
  ;;

  let read (i : Signal.t I.t) pin = Signal.bit i.i pin

  let replace_bit signal pin value =
    Signal.bits_lsb signal
    |> List.mapi ~f:(fun index bit -> if index = pin then value else bit)
    |> Signal.concat_lsb
  ;;

  let drive (o : Signal.t O.t) pin value =
    { O.o = replace_bit o.o pin value; oe = replace_bit o.oe pin Signal.vdd }
  ;;

  let set_input (o : Signal.t O.t) pin = { o with oe = replace_bit o.oe pin Signal.gnd }

  module Sim = struct
    type t =
      { undriven : bool
      ; net : int array (* A pin's parent in a union-find over jumpered pins. *)
      ; external_ : bool option array
      }

    let create ?(undriven = false) () =
      { undriven
      ; net = Array.init num_pins ~f:Fn.id
      ; external_ = Array.create ~len:num_pins None
      }
    ;;

    let rec root t pin = if t.net.(pin) = pin then pin else root t t.net.(pin)
    let jumper t a b = t.net.(root t a) <- root t b
    let drive t pin level = t.external_.(pin) <- level

    let model t (o : Bits.t ref O.t) (i : Bits.t ref I.t) =
      let bit bits index = Bits.to_int (Bits.select bits index index) = 1 in
      let drivers = Array.create ~len:num_pins [] in
      for pin = 0 to num_pins - 1 do
        let net = root t pin in
        if bit !(o.oe) pin
        then
          drivers.(net)
          <- (Printf.sprintf "FPGA on pin %d" pin, bit !(o.o) pin) :: drivers.(net);
        Option.iter t.external_.(pin) ~f:(fun level ->
          drivers.(net)
          <- (Printf.sprintf "outside on pin %d" pin, level) :: drivers.(net))
      done;
      let level net =
        match drivers.(net) with
        | [] -> t.undriven
        | (_, first) :: _ as all ->
          if List.exists all ~f:(fun (_, level) -> Bool.( <> ) level first)
          then
            raise_s
              [%message
                "Two drivers on connected GPIO pins disagree, which shorts two outputs"
                  ~pad
                  ~drivers:(List.rev all : (string * bool) list)];
          first
      in
      i.i
      := Bits.concat_lsb
           (List.init num_pins ~f:(fun pin -> Bits.of_bool (level (root t pin))))
    ;;
  end
end
