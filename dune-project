(lang dune 3.22)

(name otterface)

(generate_opam_files true)

(source
 (github tarides/otterface))

(authors "Cuihtlauac Alvarado <cuihtlauac@tarides.com>")

(maintainers "Cuihtlauac Alvarado <cuihtlauac@tarides.com>")

(license ISC)

(package
 (name otterface)
 (synopsis
  "Infer the outerface of an OCaml compilation unit, and mock signatures")
 (description
  "Two tools. otterface infers the outerface of an OCaml compilation unit, or of a library: a cut-down signature of everything it uses from other modules, written to a .mlo file, the counterpart of `ocamlc -i`. mockerface turns signatures (.mlo, .mli, .cmi) into mock modules: type-check-only, failing stubs, or hooks that a test configures and that record their calls. Both need the compiler they were built with: OCaml 5.5.")
 (maintenance_intent "(latest)")
 (depends
  (ocaml
   (and
    (>= 5.5.0)
    (< 5.6)))
  (cmdliner
   (>= 2.0))))
