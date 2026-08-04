(lang dune 3.11)
(name quartzite)

(package
 (name quartzite)
 (depends
  (ocaml (>= 5.1.0))
  (hardcaml (and (>= v0.17.0) (< v0.18~)))
  (ppx_hardcaml (and (>= v0.17.0) (< v0.18~)))
  (ppx_jane (and (>= v0.17) (< v0.18~)))
  (core_unix (and (>= v0.17) (< v0.18~)))
  (ppx_expect (and :with-test (>= v0.17) (< v0.18~)))
  (hardcaml_waveterm (and :with-test (>= v0.17.0) (< v0.18~)))
  ; Only needed for `dune build @doc`, which is also the only thing that checks the
  ; markup inside doc comments. Nothing in `dune build` or `dune runtest` looks at it.
  (odoc :with-doc)))
