(* constraints.mli *)
open! Base

(** Generates the three Quartus project files for a board.

    Nothing in here knows the name of a board or of a peripheral; it all comes out of
    [Board_intf.S]. That means a board added later gets its constraint files, and the
    tests that check them, without any changes here. *)

(* The result signature doesn't mention any type from the board, so the parameter doesn't
   need a name. *)
module Make (_ : Board_intf.S) : sig
  (** Pin and global assignments.

      Every pin gets its own explicit IO_STANDARD line. A pin you leave alone does not
      inherit the project-wide 3.3 V setting, it defaults to 2.5 V, and a 2.5 V pin
      sharing an I/O bank with 3.3 V pins makes the design unfittable:

      {v
        Error (169026): Pin hex3[3] with I/O standard assignment 2.5 V is
        incompatible with I/O bank 7 ... which has a VCCIO requirement of 3.3V
      v}

      We do also emit a global STRATIX_DEVICE_IO_STANDARD, but that's only a backstop for
      pins the design never mentions. [Test_constraints] checks that the number of
      IO_STANDARD lines matches the number of location assignments.

      The file also turns on TIMEQUEST_REPORT_WORST_CASE_TIMING_PATHS, so that the timing
      analyser records the tightest paths per clock and corner instead of only their
      slack. [Report.worst_paths] reads them, and without the assignment there is nothing
      to read.

      NUM_PARALLEL_PROCESSORS is set to ALL. An unset assignment makes Quartus compile
      on one processor and emit Warning (18236) on every design, so the file sets it
      rather than the allowlist carrying the warning. [Toolchain.with_seed] strips the
      line and writes a per-job count in its place, since a sweep runs several compiles
      at once.

      [top] is the module [Rtl_generator] emits, and names both the VERILOG_FILE and by
      default the TOP_LEVEL_ENTITY. A design that supplies its own wrapper overrides the
      second through [build_inputs].

      Global assignments come from three places that do not see each other: this module,
      the board's [global_assignments], and the device and design through [build_inputs].
      All three are names and values, rendered by [Build_inputs.qsf_line], so the check
      below compares values it was given and never text it has to take apart. Quartus
      keeps the last value it reads for an assignment, so one name given two values here
      would leave one of the three with a setting that never reaches the fitter. Raises
      instead, naming the assignment and both values. The same value contributed twice
      emits one line. File lists and search paths are exempt, since a name there carries
      one entry per line; [Build_inputs.assignment_is_repeatable] holds that list.

      A board's [raw_qsf_lines] are emitted verbatim and are not checked.

      A design's instance assignments follow all of that, in a block before the pin
      table. They are checked when they combine, on the pair of name and target, since
      one name applies to as many nodes as a design names. *)
  val qsf : ?build_inputs:Build_inputs.t -> project:string -> top:string -> unit -> string

  (** Timing constraints, from the board's [clocks] and [sdc_constraints] plus whatever
      its peripherals contribute, so they can't drift away from the board definition.

      A design contributes through [build_inputs], which is where a PLL's
      [derive_pll_clocks] comes from.

      Every clock the board declares gets a [create_clock] including one that no design 
      reads. The port exists either way, because [Rtl_generator.Top.I] declares one per
      entry in [clocks], and constraining it stops the timing analyser inventing a
      default period for it. The cost is a Quartus warning if the fitter optimises the
      port away.

      The board's [related_clock_groups] becomes one [set_clock_groups -asynchronous]
      covering every clock it declares: one group per list, and a group of its own for
      every clock named in none. Without it the timing analyser relates all three
      DE10-Lite oscillators, and a path between two separate crystals is reported as
      meeting timing on a phase relationship that does not exist. A design carrying a
      signal from one group to another has to resynchronise it with
      [Utilities.synchronizer]. Nothing analyses the crossing, so nothing reports it
      going wrong.

      PLL outputs are not covered. [Sdc.Derive_pll_clocks] declares each against the
      reference it was generated from, which relates those two, and leaves the generated
      clock in no group: a clock named in none is related to every other clock, so a path
      from a second oscillator into a PLL domain is still analysed. A design with a PLL
      that crosses such a domain boundary contributes the group itself through
      [build_inputs], naming the generated clock alongside its reference:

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

      [set_clock_groups] statements accumulate, so that one cuts the PLL domain from the
      other two oscillators and leaves this one in place.

      The list is sorted with [Sdc.sort] rather than emitted in the order it was
      assembled, since a .sdc has to declare a clock before anything refers to it. One
      blank line separates each group of constraints from the next. *)
  val sdc : ?build_inputs:Build_inputs.t -> unit -> string

  (** The project file. [quartus_version] is passed in rather than hardcoded.
      [Toolchain.version] is where it normally comes from. *)
  val qpf : project:string -> quartus_version:string -> string

  (** Writes project.qsf, project.sdc and project.qpf into [dir], which must exist. The
      files a design generates are not written here. [Project.emit] does that, since it
      is what knows the directory is for one build. *)
  val write_all
    :  ?build_inputs:Build_inputs.t
    -> dir:string
    -> project:string
    -> top:string
    -> quartus_version:string
    -> unit
    -> unit
end
