The .mlo lets the unit compile, not only type-check: compiling Lazy.force
needs CamlinternalLazy.force_lazy_block, which no source names. A compiler
configured for AFL instrumentation (afl_instrument) calls
CamlinternalLazy.force_gen instead, and the outerface follows it.

  $ cat > foo.ml <<'EOF'
  > let x = lazy (print_endline "x")
  > let () = Lazy.force x
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c foo.ml
  $ if [ "$OCAML_AFL" = true ]; then
  >   f=force_gen; else f=force_lazy_block; fi
  $ grep -c "val $f :" foo.mlo
  1
  $ sed -n '/^module Stdlib__Lazy/,$p' foo.mlo
  module Stdlib__Lazy :
  sig
    type 'a t = 'a CamlinternalLazy.t
    external force : 'a t -> 'a = "%lazy_force"
  end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles
