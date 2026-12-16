By default Stdlib and CamlinternalFormatBasics stay real, and each
Stdlib__X module the unit imports is mocked.

  $ cat > foo.ml <<'EOF'
  > let l = List.map succ [ 1 ]
  > let () = Printf.printf "%d\n" (List.length l)
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c foo.ml
  $ cat foo.mlo
  module Stdlib__List :
  sig val length : 'a list -> int val map : ('a -> 'b) -> 'a list -> 'b list
  end
  module Stdlib__Printf :
  sig val printf : ('a, out_channel, unit) format -> 'a end
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$(ocamlc -where)/stdlib.cmi" "$(ocamlc -where)/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

--mock-stdlib mocks them too; the check then runs with -nostdlib.

  $ otterface --mock-stdlib -o full.mlo -- ocamlc -c foo.ml
  $ grep '^module' full.mlo
  module CamlinternalFormatBasics :
  module Stdlib :
  module Stdlib__List :
  module Stdlib__Printf :
  $ sed -n '/^module Stdlib :/,/^end/p' full.mlo
  module Stdlib :
  sig
    external succ : int -> int = "%succint"
    type out_channel
    type ('a, 'b, 'c, 'd, 'e, 'f) format6 =
      ('a, 'b, 'c, 'd, 'e, 'f) CamlinternalFormatBasics.format6
    type ('a, 'b, 'c, 'd) format4 = ('a, 'b, 'c, 'c, 'c, 'd) format6
    type ('a, 'b, 'c) format = ('a, 'b, 'c, 'c) format4
    module List = Stdlib__List
    module Printf = Stdlib__Printf
  end

The format string is typed through CamlinternalFormatBasics: the
constructors it builds are used, the others are marked.

  $ grep -c 'otterface.unused' full.mlo
  42
  $ mockerface full.mlo -o full
  $ ocamlc -c -nostdlib -nocwd -I full foo.ml && echo sound
  sound
