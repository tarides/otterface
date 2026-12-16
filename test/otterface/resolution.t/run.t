Compiling is not enough: every name must resolve as against the real
dependencies. Without u, r.x would resolve to t's field; without Bar's
print_endline, the call would go to Stdlib's.

  $ cat > bar.mli <<'EOF'
  > type t = { x : int }
  > type u = { x : string }
  > val print_endline : string -> unit
  > val unused : int
  > EOF
  $ ocamlc -c bar.mli
  $ cat > foo.ml <<'EOF'
  > open Bar
  > let f r = r.x
  > let () = print_endline "hi"
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c -I . foo.ml
  $ cat foo.mlo
  module Bar : sig type u = {
                     x: string } val print_endline : string -> unit end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

include Bar exports all of Bar: nothing can go.

  $ printf 'include Bar\n' > inc.ml
  $ otterface -- ocamlc -c -I . inc.ml
  module Bar :
  sig
    type t = {
      x: int [@otterface.unused ]}
    type u = {
      x: string [@otterface.unused ]}
    val print_endline : string -> unit
    val unused : int
  end
