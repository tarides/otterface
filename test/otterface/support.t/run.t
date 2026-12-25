Translation loads units that typing does not: CamlinternalLazy for a lazy
pattern, CamlinternalOO for an object, CamlinternalMod for recursive
modules that call each other. They are mocked when the unit needs them.

  $ cat > foo.ml <<'EOF'
  > let f = function lazy x -> x
  > let o = object method m = 1 end
  > module rec A : sig val f : int -> int end = struct
  >   let f n = if n = 0 then 0 else B.g (n - 1)
  > end
  > and B : sig val g : int -> int end = struct
  >   let g n = A.f n
  > end
  > EOF
  $ otterface -o foo.mlo -- ocamlc -c foo.ml
  $ sed -n 's/^module \([A-Za-z_]*\) .*/\1/p' foo.mlo
  CamlinternalLazy
  CamlinternalOO
  Stdlib__Obj
  CamlinternalMod
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo compiles
  compiles

A unit compiled with -nostdlib, as dune compiles a library's alias module,
does not see the support units of the standard library: none is mocked,
with Stdlib mocked or not.

  $ mkdir nostd && cd nostd
  $ touch empty.ml
  $ otterface --mock-stdlib -- ocamlc -nopervasives -nostdlib -c empty.ml
  $ otterface -- ocamlc -nopervasives -nostdlib -c empty.ml

A unit compiled with -nopervasives does not open Stdlib, which otterface
must not open either to read the interfaces it uses: here no Stdlib can be
found.

  $ printf 'type t = A | B\nlet a = A\n' > base.ml
  $ printf 'let x = Base.a\n' > user.ml
  $ ocamlc -nopervasives -nostdlib -c base.ml
  $ otterface -- ocamlc -nopervasives -nostdlib -c -I . user.ml
  module Base : sig type t val a : t end

The same with Stdlib mocked: the mocks too are compiled without opening
Stdlib, which the command cannot see.

  $ otterface --mock-stdlib -o user.mlo -- ocamlc -nopervasives -nostdlib -c -I . user.ml
  $ cat user.mlo
  module Base : sig type t val a : t end
  $ mockerface user.mlo -o mocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I mocks user.ml && echo compiles
  compiles

A unit compiled with -nopervasives alone sees Stdlib without opening it:
its support units are mocked as for any other unit.

  $ printf 'let f = function lazy x -> x\nlet g l = Stdlib.Lazy.force l\n' > lz.ml
  $ otterface -o lz.mlo -- ocamlc -nopervasives -c lz.ml
  $ if [ "$OCAML_AFL" = true ]; then
  >   f=force_gen; else f=force_lazy_block; fi
  $ grep -c "val $f :" lz.mlo
  1
  $ awk '/^module /{skip = /^module CamlinternalLazy/} !skip' lz.mlo
  module Stdlib__Lazy :
  sig type 'a t external force : 'a t -> 'a = "%lazy_force" end
  $ mockerface lz.mlo -o lzmocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I ../real -I lzmocks lz.ml && echo compiles
  compiles
  $ otterface --mock-stdlib -o lzs.mlo -- ocamlc -nopervasives -c lz.ml
  $ grep -c "val $f :" lzs.mlo
  1
  $ awk '/^module /{skip = /^module CamlinternalLazy/} !skip' lzs.mlo
  module Stdlib : sig module Lazy = Stdlib__Lazy end
  module Stdlib__Lazy :
  sig type 'a t external force : 'a t -> 'a = "%lazy_force" end
  $ mockerface lzs.mlo -o lzsmocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I lzsmocks lz.ml && echo compiles
  compiles

A unit compiled with -nopervasives that names nothing of Stdlib, with
Stdlib mocked: the mocks of the support units name Obj for Stdlib__Obj
(the compiler's printer writes it so whenever Stdlib.Obj can be found),
which only the mock of Stdlib resolves, so Stdlib is mocked first.

  $ printf 'let x = 1\n' > p.ml
  $ otterface --mock-stdlib -o p.mlo -- ocamlc -nopervasives -c p.ml
  $ cat p.mlo
  $ mockerface p.mlo -o pmocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I pmocks p.ml && echo compiles
  compiles

The same when the standard library is reached only through -H: translation
still finds the support units there.

  $ otterface --mock-stdlib -o h.mlo -- ocamlc -nopervasives -nostdlib -c -I . -H "$OCAML_WHERE" user.ml
  $ cat h.mlo
  module Stdlib : sig  end
  module Base : sig type t val a : t end
  $ mockerface h.mlo -o hmocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I hmocks user.ml && echo compiles
  compiles
