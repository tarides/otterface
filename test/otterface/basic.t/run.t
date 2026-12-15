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
  $ ocamlc -c -nocwd -I mocks foo.ml && echo sound
  sound

-v reports progress on standard error.

  $ otterface -v -- ocamlc -c -I . foo.ml 2>&1 >/dev/null | grep -v ' items ' | sed 's/[0-9.]* s$/N s/; s/^otterface: [0-9]* checks/otterface: N checks/'
  otterface: starting from 4 mocks (seeded, outlined)
  otterface: N checks in N s
