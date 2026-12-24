The compiler records as imports of a unit the imports, with their CRCs, of
every interface it reads, without reading them: here Other, which Base's
interface names but the unit's command cannot see. An import whose
interface is not on the load path was never read, so it is not mocked.

  $ mkdir o b
  $ printf 'type t\n' > o/other.mli
  $ printf 'val o : Other.t\nval a : int\n' > b/base.mli
  $ ocamlc -c o/other.mli
  $ ocamlc -c -I o b/base.mli
  $ printf 'let x = Base.a\n' > user.ml
  $ otterface -o user.mlo -- ocamlc -c -I b user.ml
  $ cat user.mlo
  module Base : sig val a : int end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo compiles
  compiles

The same for a unit compiled with -nopervasives -nostdlib whose dependency
was compiled against Stdlib: the unit imports Stdlib and
CamlinternalFormatBasics, which it cannot see.

  $ mkdir n && cd n
  $ printf 'type t = A | B\nlet a = A\nlet l = [1]\n' > base.ml
  $ ocamlc -c base.ml
  $ printf 'let x = Base.a\n' > user.ml
  $ otterface --mock-stdlib -o user.mlo -- ocamlc -nopervasives -nostdlib -c -I . user.ml
  $ cat user.mlo
  module Base : sig type t val a : t end
  $ mockerface user.mlo -o mocks
  $ ocamlc -c -nopervasives -nostdlib -nocwd -I mocks user.ml && echo compiles
  compiles
