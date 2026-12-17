Every Stdlib interface prints to source that recompiles, and printing the
recompiled interface gives the same text.

  $ W=$(ocamlc -where)
  $ n=0; for f in $W/stdlib.cmi $W/stdlib__*.cmi $W/camlinternal*.cmi; do
  >   b=$(basename $f .cmi); n=$((n+1))
  >   mockerface $f -o a/$b 2>/dev/null || echo "does not recompile: $b"
  >   mockerface a/$b/$b.cmi -o b/$b 2>/dev/null || echo "second print fails: $b"
  >   cmp -s a/$b/$b.mli b/$b/$b.mli || echo "not idempotent: $b"
  > done; echo "$n interfaces checked"
  71 interfaces checked

Each mock and its real interface include each other: the mock is the same
interface, its externals of C functions demoted to values.

  $ faithful -I "$W" a/*/*.cmi
  71 interfaces, 0 not equivalent to their mock

The re-exports that other printers turn into cyclic definitions keep their
qualification, and Stdlib's aliases keep their raw targets.

  $ grep -h 'type fpclass =' -A1 a/stdlib__Float/stdlib__Float.mli
  type fpclass = Stdlib.fpclass =
    | FP_normal 
  $ grep -h '^module Arg' a/stdlib/stdlib.mli
  module Arg = Stdlib__Arg
