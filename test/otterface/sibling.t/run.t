A unit of the library named like a Stdlib module shadows it, as the
compiler adds the units of every directory but the standard library's after
opening Stdlib: here Option is the sibling, not Stdlib.Option.

  $ cat > option.mli <<'EOF'
  > type t = int
  > val unused : int
  > EOF
  $ printf 'val f : Option.t -> unit\n' > a.mli
  $ ocamlc -c option.mli a.mli
  $ printf 'let g = A.f\n' > foo.ml
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles

The same with Stdlib mocked: its mock sits apart from the others, as the
real one does.

  $ otterface --mock-stdlib -- ocamlc -c -I . foo.ml | grep -A1 '^module Option'
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end

A unit only -H provides does not shadow Stdlib: Option.some is Stdlib's,
while A's signature still means the hidden Option.

  $ mkdir h lib
  $ mv option.mli option.cmi h/ && rm a.cmi && mv a.mli lib/
  $ (cd lib && ocamlc -c -I ../h a.mli)
  $ printf 'let g = A.f\nlet o = Option.some 1\n' > hfoo.ml
  $ otterface -- ocamlc -c -I lib -H h hfoo.ml
  module Option : sig type t end
  module A : sig val f : Option.t -> unit end
  module Stdlib__Option : sig val some : 'a -> 'a option end

Inside a unit named like a Stdlib module, the name means Stdlib's module,
since a unit does not see itself: either's Either re-exports
Stdlib.Either.t, so the mocks start with Stdlib__Either (pruned here, since
t need not be concrete).

  $ mkdir e
  $ cat > e/either.mli <<'EOF'
  > type ('a, 'b) t = ('a, 'b) Stdlib.Either.t = Left of 'a | Right of 'b
  > val left : 'a -> ('a, 'b) t
  > EOF
  $ cat > e/either.ml <<'EOF'
  > type ('a, 'b) t = ('a, 'b) Stdlib.Either.t = Left of 'a | Right of 'b
  > let left = Stdlib.Either.left
  > EOF
  $ (cd e && ocamlc -c either.mli either.ml)
  $ printf 'let x : (int, int) Either.t = Either.left 1\n' > efoo.ml
  $ otterface -o efoo.mlo -- ocamlc -c -I e efoo.ml
  $ cat efoo.mlo
  module Either : sig type ('a, 'b) t val left : 'a -> ('a, 'b) t end
  $ mockerface efoo.mlo -o emocks
  $ ocamlc -c -nostdlib -nocwd -I real -I emocks efoo.ml && echo compiles
  compiles
  $ otterface --mock-stdlib -- ocamlc -c -I e efoo.ml
  module Stdlib : sig  end
  module Either : sig type ('a, 'b) t val left : 'a -> ('a, 'b) t end
