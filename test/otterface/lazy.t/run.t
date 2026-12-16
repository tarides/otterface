The .mlo lets the unit compile, not only type-check: compiling Lazy.force
needs CamlinternalLazy.force_lazy_block, which no source names.

  $ cat > foo.ml <<'EOF'
  > let x = lazy (print_endline "x")
  > let () = Lazy.force x
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c foo.ml
  $ cat foo.mlo
  module CamlinternalLazy :
  sig type 'a t = 'a lazy_t val force_lazy_block : 'a lazy_t -> 'a end
  module Stdlib__Lazy :
  sig
    type 'a t = 'a CamlinternalLazy.t
    external force : 'a t -> 'a = "%lazy_force"
  end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles
