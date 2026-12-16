A type whose definition no code needs becomes abstract.

  $ cat > bar.mli <<'EOF'
  > type t = int
  > val x : t
  > val f : t -> unit
  > EOF
  $ ocamlc -c bar.mli
  $ printf 'let () = Bar.f Bar.x\n' > foo.ml
  $ otterface -- ocamlc -c -I . foo.ml
  module Bar : sig type t val x : t val f : t -> unit end

When the code relies on the equation, it stays.

  $ printf 'let () = Bar.f (Bar.x + 1)\n' > plus.ml
  $ otterface -- ocamlc -c -I . plus.ml
  module Bar : sig type t = int val x : t val f : t -> unit end

A re-exported variant keeps its constructors but loses the equation it does
not need. Baz, which the unit never names, is imported through Qux's
definition, seeded, and pruned away.

  $ cat > baz.mli <<'EOF'
  > type w = A | B
  > val unused : w
  > EOF
  $ cat > qux.mli <<'EOF'
  > type w = Baz.w = A | B
  > EOF
  $ ocamlc -c baz.mli qux.mli
  $ printf 'let n = function Qux.A -> 0 | Qux.B -> 1\n' > match.ml
  $ otterface -o match.mlo -- ocamlc -c -I . match.ml
  $ cat match.mlo
  module Qux : sig type w =
                     | A 
                     | B  end
  $ mockerface match.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks match.ml && echo sound
  sound
