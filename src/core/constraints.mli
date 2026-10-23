open! Base

(** Generates the three Quartus project files for a board.

    Nothing here names a board or a peripheral. Everything comes from [Board_intf.S]. *)

module Make (_ : Board_intf.S) : sig
  (** Pin and global assignments.

      Every pin gets its own IO_STANDARD line. Quartus gives a pin with no assignment
      2.5 V instead of the project-wide setting, and a 2.5 V pin in a bank of 3.3 V pins
      cannot be fitted:

      {v
        Error (169026): Pin hex3[3] with I/O standard assignment 2.5 V is
        incompatible with I/O bank 7 ... which has a VCCIO requirement of 3.3V
      v}

      The file also sets a global STRATIX_DEVICE_IO_STANDARD, which covers pins the
      design never mentions. [Test_constraints] checks that the number of IO_STANDARD
      lines matches the number of location assignments.

      TIMEQUEST_REPORT_WORST_CASE_TIMING_PATHS is on, so the timing analyser records the
      tightest paths per clock and corner instead of their slack alone.
      [Report.worst_paths] reads them, and without the assignment there is nothing to
      read.

      NUM_PARALLEL_PROCESSORS is ALL. Left unset, Quartus compiles on one processor and
      reports Warning (18236) on every design. [Toolchain.with_seed] replaces the line
      with a per-job count, since a seed sweep runs several compiles at once.

      [top] is the module [Rtl_generator] emits. It names the VERILOG_FILE and, by
      default, the TOP_LEVEL_ENTITY. A design with its own wrapper overrides the second
      through [build_inputs].

      Global assignments come from: this module, the board's [global_assignments], and
      the device and design through [build_inputs]. All three are names and values
      rendered by [Build_inputs.qsf_line], so the check below compares the values it was
      given and never parses text. Quartus keeps the last value it reads for an
      assignment, so one name with two values would leave one of the three with a setting
      that never reaches the fitter. This raises instead, and names the assignment and
      both values. One value contributed twice emits one line.
      [Build_inputs.assignment_is_repeatable] holds that list.

      A board's [raw_qsf_lines] are emitted verbatim and are not checked.

      A design's instance assignments come after all of that, in a block before the pin
      table. They are checked on the pair of name and target, since one name can apply to
      as many nodes as a design names.

      The pin table is the board's pins minus [Build_inputs.pins_left_off]: the pins the
      design's top level has no port for. *)
  val qsf : ?build_inputs:Build_inputs.t -> project:string -> top:string -> unit -> string

  (** Timing constraints, from the board's [clocks] and [sdc_constraints] and what its
      peripherals contribute. A design contributes through [build_inputs], which is where a
      PLL's [Sdc.Derive_pll_clocks] comes from.

      Every clock on the design's top level gets a create_clock. A clock input the design
      does not read is in [Build_inputs.pins_left_off], has no port, and gets none.

      The pins in [Build_inputs.pins_left_off] take the rest of the .sdc with them:
      [Sdc.without_ports] drops a constraint whose port or clock collection names only
      those, and drops a clock from every group that lists it. A clock whose creating
      constraint is dropped, e.g., a generated clock on a port left off, is gone too, so
      the constraints that name only it are dropped as well.

      The board's [related_clock_groups] becomes one set_clock_groups -asynchronous
      covering every clock: one group per list, and a group of its own for every clock in
      none. A design carrying a signal from one group to another must resynchronise it
      with [Utilities.synchronizer]. Nothing analyses that crossing.

      PLL outputs are not covered here. [Sdc.Derive_pll_clocks] declares each output
      against the reference it came from, which relates those two and leaves the generated
      clock in no group. A clock in no group is related to every other clock, so a path
      from a second oscillator into a PLL domain is still analysed. A design that crosses
      such a boundary contributes the group itself, naming the generated clock alongside its
      reference:

      {[
        Build_inputs.sdc
          [ Sdc.Derive_pll_clocks
          ; Sdc.Asynchronous_clock_groups
              [ [ "clk50"; "pixel_pll|auto_generated|pll1|clk[0]" ]
              ; [ "clk50_2" ]
              ; [ "adc_clk" ]
              ]
          ]
      ]}

      set_clock_groups statements accumulate, so that one cuts the PLL domain from the
      other two oscillators and leaves the board's own group in place.

      The list is sorted with [Sdc.sort] instead of being emitted in assembly order, since a
      .sdc must declare a clock before anything refers to it. *)
  val sdc : ?build_inputs:Build_inputs.t -> unit -> string

  (** The project file. [quartus_version] is a parameter, and normally comes from
      [Toolchain.version]. *)
  val qpf : project:string -> quartus_version:string -> string

  (** Writes project.qsf, project.sdc and project.qpf into [dir], which must exist. The
      files a design generates are written by [Project.emit] which knows the directory
      belongs to one build. *)
  val write_all
    :  ?build_inputs:Build_inputs.t
    -> dir:string
    -> project:string
    -> top:string
    -> quartus_version:string
    -> unit
    -> unit
end
