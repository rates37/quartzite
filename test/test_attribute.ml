(* test_attribute.ml *)
open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module Attribute = Quartzite_max10.Attribute

let show attribute =
  let value =
    match Rtl_attribute.value attribute with
    | None -> "(none)"
    | Some (Bool b) -> Bool.to_string b
    | Some (Int i) -> Int.to_string i
    | Some (String s) -> s
  in
  printf "%-18s %s\n" (Rtl_attribute.name attribute) value
;;

let%expect_test "the names and values Quartus is given" =
  List.iter
    ~f:show
    Attribute.
      [ keep true
      ; preserve true
      ; noprune true
      ; dont_merge true
      ; maxfan 4
      ; useioff true
      ; direct_enable false
      ; altera_attribute "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF"
      ; custom "ramstyle" "MLAB, no_rw_check"
      ; Ram_style.block
      ; Ram_style.mlab
      ; Ram_style.logic
      ; Ram_style.no_rw_check
      ; Ram_style.block_no_rw_check
      ; Rom_style.block
      ; Fsm_encoding.one_hot
      ; Fsm_encoding.user
      ; Mult_style.dsp
      ];
  [%expect
    {|
    keep               true
    preserve           true
    noprune            true
    dont_merge         true
    maxfan             4
    useioff            true
    direct_enable      false
    altera_attribute   -name AUTO_SHIFT_REGISTER_RECOGNITION OFF
    ramstyle           MLAB, no_rw_check
    ramstyle           M9K
    ramstyle           MLAB
    ramstyle           logic
    ramstyle           no_rw_check
    ramstyle           M9K, no_rw_check
    romstyle           M9K
    syn_encoding       one-hot
    syn_encoding       user
    multstyle          dsp
    |}]
;;

let%expect_test "the block RAM name comes from the device family" =
  (* Both families use the M9K, so the two agree for now. Routing the attributes
     through the device so that a family whose block RAM is not the M9K gets
     the right name without call site changing. *)
  show Quartzite_max10.Attribute.Ram_style.block;
  show Quartzite_cyclone4.Attribute.Ram_style.block;
  [%expect
    {|
    ramstyle           M9K
    ramstyle           M9K
    |}]
;;

let%expect_test "apply attaches to a signal, and accumulates" =
  let signal = Attribute.apply [ Attribute.preserve true ] (wire 1) in
  let signal = Attribute.apply [ Attribute.dont_merge true ] signal in
  List.iter (Signal.attributes signal) ~f:show;
  [%expect
    {|
    dont_merge         true
    preserve           true
    |}]
;;

(* A two-stage synchroniser. Both registers hold the same value one cycle apart, so
   synthesis is free to merge them into one and defeat the chain. [preserve] and
   [dont_merge] stop it. *)
let synchronizer (module A : Attribute_intf.S) ~clock ~stages signal =
  let spec = Reg_spec.create ~clock () in
  let attributes = A.[ preserve true; dont_merge true ] in
  List.init stages ~f:Fn.id
  |> List.fold ~init:signal ~f:(fun signal stage ->
    A.apply attributes (reg spec signal -- [%string "sync_%{stage#Int}"]))
;;

let%expect_test "the attributes reach the generated Verilog" =
  let clock = input "clock" 1 in
  let synchronized =
    synchronizer (module Attribute) ~clock ~stages:2 (input "async_in" 1)
  in
  Rtl.print Verilog (Circuit.create_exn ~name:"sync" [ output "q" synchronized ]);
  [%expect
    {|
    module sync (
        clock,
        async_in,
        q
    );

        input clock;
        input async_in;
        output q;

        wire _9;
        wire vdd;
        (* dont_merge=1,preserve=1 *)
        reg sync_0;
        (* dont_merge=1,preserve=1 *)
        reg sync_1;
        assign _9 = 1'b0;
        assign vdd = 1'b1;
        always @(posedge clock) begin
            sync_0 <= async_in;
        end
        always @(posedge clock) begin
            sync_1 <= sync_0;
        end
        assign q = sync_1;

    endmodule
    |}]
;;
