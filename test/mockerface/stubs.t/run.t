Failing stubs always link; a program starts unless a linked module holds a
value no stub can build, and fails at the first call to a stub. Bar holds
five such values: they are named in warnings, and Bar stops at startup. The
value inside the functor Make2 raises only when Make2 is applied.

  $ mockerface --stubs baz.mli bar.mli -o mocks
  mockerface: warning: no value for Bar.handle : Baz.handle; it raises Assert_failure when Bar is initialised
  mockerface: warning: no value for Bar.cell : 'a option ref; it raises Assert_failure when Bar is initialised
  mockerface: warning: no value for Bar.pv : [< `A | `B ]; it raises Assert_failure when Bar is initialised
  mockerface: warning: no value for Bar.c : F(X).color; it raises Assert_failure when Bar is initialised
  mockerface: warning: no value for Bar.obj : < m : int >; it raises Assert_failure when Bar is initialised
  mockerface: warning: no value for Bar.Make2(Y).v : Y.t; it raises Assert_failure when Bar.Make2 is applied
  $ ls mocks
  bar.cmi
  bar.cmo
  bar.ml
  bar.mli
  baz.cmi
  baz.cmo
  baz.ml
  baz.mli
  $ ocamlc -I mocks mocks/baz.cmo mocks/bar.cmo foo.ml -o foo.byte
  $ { ./foo.byte; echo "exit $?"; } 2>&1 | tr '\\' /
  Fatal error: exception File "mocks/bar.ml", line 20, characters 13-19: Assertion failed
  exit 2

Without those values, the program runs: functions raise when called,
externals and dummy values work.

  $ mkdir quiet && grep -v -e '^val handle' -e '^val cell' -e '^val c :' \
  >   -e '^val obj' -e '^val pv' bar.mli > quiet/bar.mli
  $ mockerface --stubs baz.mli quiet/bar.mli -o quiet_mocks
  mockerface: warning: no value for Bar.Make2(Y).v : Y.t; it raises Assert_failure when Bar.Make2 is applied
  $ ocamlc -I quiet_mocks quiet_mocks/baz.cmo quiet_mocks/bar.cmo foo.ml -o foo.byte
  $ ./foo.byte | tr '\\' /
  started
  Bar.f: raised File "quiet_mocks/bar.ml", line 11, characters 29-35: Assertion failed
  Bar.g: raised File "quiet_mocks/bar.ml", line 12, characters 10-16: Assertion failed
  Bar.Safe.make: raised File "quiet_mocks/bar.ml", line 23, characters 13-19: Assertion failed
  M.add: raised File "quiet_mocks/bar.ml", line 45, characters 16-22: Assertion failed
  Bar.Tree.size: raised File "quiet_mocks/bar.ml", line 55, characters 6-12: Undefined recursive module
  ident works
  zero = 0, names = 0, color is Red: true
  Failed x caught
  L.length = 2
  Bar.fork: raised File "quiet_mocks/bar.ml", line 79, characters 13-19: Assertion failed
  Bar.RA.f: raised File "quiet_mocks/bar.ml", line 90, characters 6-12: Undefined recursive module
  v = `B 0, gi is GI: true, uv is U 0: true

The same stubs compile natively.

  $ ocamlopt -w -a -I quiet_mocks quiet_mocks/baz.ml quiet_mocks/bar.ml foo.ml -o foo.exe
  $ ./foo.exe | head -3 | tr '\\' /
  started
  Bar.f: raised File "quiet_mocks/bar.ml", line 11, characters 29-35: Assertion failed
  Bar.g: raised File "quiet_mocks/bar.ml", line 12, characters 10-16: Assertion failed

A dummy holding mutable state is annotated with its type, so that its weak
type variables do not escape the scope of local types.

  $ grep change_log quiet_mocks/bar.ml
  let (change_log : (change -> unit) ref) =

A function with a polymorphic parameter is annotated with its type, which
its stub needs to type-check.

  $ printf "val apply : ('a. 'a -> 'a) -> int -> int\n" > poly.mli
  $ mockerface --stubs poly.mli -o poly
  $ cat poly/poly.ml
  let (apply : ('a . 'a -> 'a) -> int -> int) = fun _ _ -> assert false
