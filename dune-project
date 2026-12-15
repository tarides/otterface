(lang dune 3.17)

(name otterface)

(generate_opam_files true)

(authors "Cuihtlauac Alvarado <cuihtlauac@tarides.com>")

(maintainers "Cuihtlauac Alvarado <cuihtlauac@tarides.com>")

(package
 (name otterface)
 (synopsis
  "Infer the outerface of an OCaml compilation unit, and mock signatures")
 (depends
  (ocaml
   (>= 5.5))
  (cmdliner
   (>= 2.0))))
