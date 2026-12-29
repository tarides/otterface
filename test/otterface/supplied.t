An interface otterface cannot print, written by hand: --interface UNIT=FILE
stands in for the one printed from UNIT's .cmi. It is checked like any mock
(the real interface must match it, the unit must resolve every name as
before) and shrunk like one, and the .mlo marks it.

Hr's N.u re-exports the outer t, which N's own t hides: no source text can
say that, and the .cmi is refused.

  $ cat > hr.mli <<'EOF2'
  > type t = A | B
  > module type S = sig type u = t = A | B val v : u end
  > module N : sig type t include S end
  > val w : int
  > EOF2
  $ ocamlc -c hr.mli
  $ printf 'let x = Hr.N.v\n' > user.ml
  $ otterface -- ocamlc -c user.ml
  otterface: error: cannot print the interface of Hr (hr.cmi): type t is hidden by N.t, but type u re-exports it with its definition after it, which no source text can express
  If otterface cannot reproduce the interface of Hr, write it by hand and give it with --interface Hr=FILE (see otterface --help).
  [1]

Written by hand, with N.u abstract:

  $ cat > hand.mli <<'EOF2'
  > type t = A | B
  > module N : sig type t type u val v : u end
  > val w : int
  > EOF2
  $ otterface -o user.mlo --interface Hr=hand.mli -- ocamlc -c user.ml
  $ cat user.mlo
  module Hr :
  sig [@@@otterface.supplied ] module N : sig type u val v : u end end
  $ mockerface user.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks user.ml && echo sound
  sound

The marker stays with the signature under source names, and through the
merge of a library's units.

  $ otterface --source-names --interface Hr=hand.mli -- ocamlc -c user.ml | grep -c 'otterface.supplied'
  1
  $ printf 'let y = Hr.w\n' > other.ml
  $ otterface --interface Hr=hand.mli -- ocamlc -c user.ml -- ocamlc -c other.ml
  module Hr :
  sig [@@@otterface.supplied ] module N : sig type u val v : u end val w : int
  end

The merge keeps an include or an open of the file, which pruning keeps or
drops whole: the library starts from the merged mocks, not from whole ones.

  $ printf 'val x : int\nval y : int\n' > inc.mli && ocamlc -c inc.mli
  $ printf 'include sig val x : int end\nval y : int\n' > inc_hand.mli
  $ printf 'let a = Inc.x\n' > ua.ml && printf 'let b = Inc.y\n' > ub.ml
  $ otterface -v --interface Inc=inc_hand.mli -- ocamlc -c ua.ml -- ocamlc -c ub.ml 2>&1 | grep -E 'whole|starting from 1 '
  otterface: starting from 1 mock (merged)
  $ otterface --interface Inc=inc_hand.mli -- ocamlc -c ua.ml -- ocamlc -c ub.ml
  module Inc :
  sig [@@@otterface.supplied ] include sig val x : int end val y : int end

An interface the real one does not match is refused.

  $ printf 'module N : sig val v : int end\n' > wrong.mli
  $ otterface --interface Hr=wrong.mli -- ocamlc -c user.ml
  otterface: error: --interface Hr=wrong.mli: this interface does not stand in for the real one:
  the real Hr does not match its mock: File "_none_", line 1:
  Error: In module N:
         Modules do not match:
           sig type t = N.t type u = t/2 = A | B val v : u end
         is not included in
           sig val v : int end
         In module N:
         Values do not match: val v : u is not included in val v : int
         The type u = t/2 is not compatible with the type int
         File "hr.mli", line 3, characters 15-21:
           Definition of type t
         File "hr.mli", line 1, characters 0-14:
           Definition of type t/2
         File "hr.mli", line 2, characters 39-48: Actual declaration
  [1]

An interface the real one matches but that changes how the unit's names
resolve (x is a Dep.t, not an int) is refused too: the error names where
the names that differ come from.

  $ printf 'type t = int\nval x : t\n' > dep.mli && ocamlc -c dep.mli
  $ printf 'type t = int\nval x : int\n' > dep-by-hand.mli
  $ printf 'let y = Dep.x\n' > usedep.ml
  $ otterface --interface Dep=dep-by-hand.mli -- ocamlc -c usedep.ml
  otterface: error: the unit does not compile the same way against mocks of its unpruned dependencies:
  names resolve differently:
  - sig:val y : Dep.t
  - v:Dep.x : Dep.t
  + sig:val y : int
  + v:Dep.x : int
  The names that differ come from Dep (given with --interface). If otterface cannot reproduce a dependency's interface, write it by hand and give it with --interface UNIT=FILE (see otterface --help). Unless an interface given that way is the cause, this is a bug of otterface: please report it.
  [1]

So is an interface for a unit the unit does not depend on, or one that is
not a .mli.

  $ otterface --interface Hr=hand.mli --interface Stdlib__List=hand.mli -- ocamlc -c user.ml
  otterface: error: --interface Stdlib__List=hand.mli: the unit does not depend on Stdlib__List
  [1]
  $ cp hand.mli hand.txt
  $ otterface --interface Hr=hand.txt -- ocamlc -c user.ml
  otterface: error: --interface Hr=hand.txt: the interface must be a .mli file
  [1]

And so is an interface for Stdlib without --mock-stdlib, which leaves Stdlib
real.

  $ otterface --interface Stdlib=hand.mli -- ocamlc -c user.ml
  otterface: error: --interface Stdlib=hand.mli: Stdlib is not mocked without --mock-stdlib
  [1]
