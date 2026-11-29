(lang dune 3.11)
(name quartzite)

(version 0.1.0)

; The version comes from the line above, not from a git tag. An opam pin from git
; would otherwise run dune subst, which reads the version from git describe.

(subst disabled)

(generate_opam_files true)

(source
 (github rates37/quartzite))

(license MIT)

(authors "Satya Jhaveri")

(maintainers "Satya Jhaveri")

(package
 (name quartzite)
 (synopsis "Intel/Altera FPGA board support for Hardcaml")
 (description
  "Write a Hardcaml design against a clean, positive-logic interface whose widths come\nfrom the board. quartzite generates the Verilog top level and the Quartus project\nfiles, finds your Quartus install, compiles, and programs the board. Currently targets the\nTerasic DE10-Lite (MAX 10) and the Terasic DE2-115 (Cyclone IV E).")
 (depends
  (ocaml (>= 5.1.0))
  (base (and (>= v0.17) (< v0.18~)))
  (core (and (>= v0.17) (< v0.18~)))
  (stdio (and (>= v0.17) (< v0.18~)))
  (hardcaml (and (>= v0.17.0) (< v0.18~)))
  (ppx_hardcaml (and (>= v0.17.0) (< v0.18~)))
  (ppx_jane (and (>= v0.17) (< v0.18~)))
  (core_unix (and (>= v0.17) (< v0.18~)))
  (dune-build-info (>= 3.11))
  (hardcaml_waveterm (and (>= v0.17.0) (< v0.18~)))
  (hardcaml_step_testbench (and (>= v0.17.0) (< v0.18~)))
  (ppx_expect (and :with-test (>= v0.17) (< v0.18~)))
  (odoc :with-doc)))
