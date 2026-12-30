Unused items go; used ones stay, with their submodule. Constructors and
fields the unit never uses are marked, not removed.

  $ cat > bar.mli <<'EOF'
  > type t = A | B of int
  > type r = { x : int; y : string }
  > type 'a box = 'a list
  > val make : int -> t
  > val unused : string -> string
  > val get : r -> int
  > module Sub : sig
  >   type u = int
  >   val f : u -> u
  >   val g : string
  > end
  > exception Oops
  > EOF
  $ ocamlc -c bar.mli
  $ cat > foo.ml <<'EOF'
  > let v = Bar.make 3
  > let n = match v with Bar.A -> 0 | _ -> Bar.Sub.f 1
  > let k (r : Bar.r) = r.x + List.length [ 1 ]
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Bar :
  sig
    type t =
      | A 
      | B of int [@otterface.unused ]
    type r = {
      x: int ;
      y: string [@otterface.unused ]}
    val make : int -> t
    module Sub : sig type u = int val f : u -> u end
  end
  module Stdlib__List : sig val length : 'a list -> int end

The outerface is sound: the unit compiles against its mocks alone.

  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

-v reports progress on standard error.

  $ otterface -v -- ocamlc -c -I . foo.ml 2>&1 >/dev/null | grep -v -e ' items ' -e ' item ' | tr -d '\r' | sed 's/[0-9.]* s$/N s/; s/^otterface: [0-9]* checks ([0-9]*/otterface: N checks (N/'
  otterface: starting from 8 mocks (seeded, outlined)
  otterface: N checks (N rejected before compiling) in N s

A constructor is marked by its own type: Bar.t and Baz.t share their
constructor names, the unit builds Bar.A and Baz.B.

  $ printf 'type t = A | B\n' > baz.mli
  $ printf 'type t = A | B\n' > qux.mli
  $ ocamlc -c baz.mli qux.mli
  $ printf 'let x = Baz.A\nlet y = Qux.B\n' > marks.ml
  $ otterface -- ocamlc -c -I . marks.ml
  module Baz : sig type t =
                     | A 
                     | B [@otterface.unused ] end
  module Qux : sig type t =
                     | A [@otterface.unused ]
                     | B  end
