With --hooks, each function behaves as the test configures it and records
its calls, through a hook in the companion module Mockerface_hooks__Bar.
The runtime that numbers calls is written once, here. Items with no hook
are stubbed as with --stubs and named in a warning.

  $ mockerface --hooks baz.mli bar.mli -o h
  mockerface: warning: no value for Bar.handle : Baz.handle; it raises Assert_failure when Bar is initialised, unless Mockerface_hooks__Bar.Handle.value is set first
  mockerface: warning: no hook for Bar.( +! ) : int -> int -> int (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Bar.dial : call -> unit (its type names call, which the hook defines); it raises Assert_failure when called
  mockerface: warning: no hook for Bar.Key.zero : t (Bar.Key is applied to a functor, so its values are the companion's); it is a fixed dummy value
  mockerface: warning: no value for Bar.Store(X).zero : elt; it raises Mockerface_runtime.Unconfigured when Bar.Store is applied, unless Mockerface_hooks__Bar.Store_.Zero is set first
  mockerface: warning: no hook for Bar.Tree (a recursive module); it is stubbed as with --stubs
  $ ls h
  bar.cmi
  bar.cmo
  bar.ml
  bar.mli
  baz.cmi
  baz.cmo
  baz.ml
  baz.mli
  mockerface_hooks__Bar.cmi
  mockerface_hooks__Bar.cmo
  mockerface_hooks__Bar.ml
  mockerface_hooks__Baz.cmi
  mockerface_hooks__Baz.cmo
  mockerface_hooks__Baz.ml
  mockerface_runtime.cmi
  mockerface_runtime.cmo
  mockerface_runtime.ml

A fixture module, linked between the companion and Bar, sets the values
Bar reads when it is initialised. The hooks of the functor Store are shared
by its applications; a behaviour is a functor over its parameter.

  $ ocamlc -I h h/mockerface_runtime.cmo h/mockerface_hooks__Baz.cmo h/baz.cmo \
  >   h/mockerface_hooks__Bar.cmo fixture.ml h/bar.cmo test.ml -o test.byte
  $ ./test.byte | tr '\\' /
  f: raised Mockerface_runtime.Unconfigured("Bar.f")
  f returns 3
  f computes 40
  f: raised Stdlib.Exit
  f #2 verbose=- name=a arg3=1
  f #3 verbose=true name=b arg3=2
  f #4 verbose=- name=c arg3=4
  f #5 verbose=- name=d arg3=5
  after reset: 0 calls
  f: raised Mockerface_runtime.Unconfigured("Bar.f")
  id: x 7
  id #7
  id #8
  length = 42
  first = x
  tag: true
  mock_t 1 = mock_t 2: false
  g: false
  g got mock_t 5: true, mock_t 0: true
  H.Failed boom
  zero = 0, handle from the fixture: true, Opt.level = 3
  Safe.make before safe: true
  ( +! ): raised File "h/mockerface_hooks__Bar.ml", line 164, characters 15-21: Assertion failed
  dial: raised File "h/mockerface_hooks__Bar.ml", line 166, characters 13-19: Assertion failed
  Tree.size: raised File "h/mockerface_hooks__Bar.ml", line 340, characters 6-12: Undefined recursive module
  Key.zero = 0
  Make().v = 0
  Store (Int0): raised Mockerface_runtime.Unconfigured("Bar.Store(X).zero")
  S1.zero = 0, S2.zero = ""
  S1.add: raised Mockerface_runtime.Unconfigured("Bar.Store(X).add")
  S1.size = 1, S2.size = 2
  add #19 instance 2
  add #20 instance 2
  add #21 instance 2
  add #23 instance 3
  add #24 instance 3
  size returns 42
  S2.add: raised Stdlib.Exit
  after reset: 0 calls
  map: 3 2
  Sub.f = 7
  Sub.f instance 3 verbose=true

The same hooks compile natively from their sources.

  $ ocamlopt -w -a -I h h/mockerface_runtime.ml h/mockerface_hooks__Baz.ml h/baz.ml \
  >   h/mockerface_hooks__Bar.ml fixture.ml h/bar.ml test.ml -o test.exe
  $ ./test.exe | head -2
  f: raised Mockerface_runtime.Unconfigured("Bar.f")
  f returns 3

Without the fixture, Bar stops when it is initialised, on the value no
dummy can build.

  $ ocamlc -I h h/mockerface_runtime.cmo h/mockerface_hooks__Baz.cmo h/baz.cmo \
  >   h/mockerface_hooks__Bar.cmo h/bar.cmo -o nofixture.byte
  $ { ./nofixture.byte; echo "exit $?"; } 2>&1 | tr '\\' /
  Fatal error: exception Assert_failure("h/bar.ml", 17, 89)
  exit 2

Other shapes: private row types, extensions with parameters, module types,
a polymorphic parameter, functors.

  $ mockerface --hooks shapes.mli -o shapes
  mockerface: warning: no hook for Shapes.apply : ('a. 'a -> 'a) -> int -> int (a parameter is polymorphic); it raises Assert_failure when called
  mockerface: warning: no hook for Shapes.Inner.f : call -> call (its type names call, which the hook defines); it raises Assert_failure when called
  mockerface: warning: no hook for Shapes.Y.zero : t (Shapes.Y is applied to a functor, so its values are the companion's); it is a fixed dummy value
  mockerface: warning: no hook for Shapes.Key.Inner.zero : int (Shapes.Key is applied to a functor, so its values are the companion's); it is a fixed dummy value
  mockerface: warning: no hook for Shapes.Hide(X).get : X.t -> int (its type names a shadowed identifier); it raises Assert_failure when called
  mockerface: warning: no hook for Shapes.Later(X).f : v -> int (its type names a shadowed identifier); it raises Assert_failure when called
  mockerface: warning: no hook for Shapes.Outer(X).Inner (a functor inside a functor); it is stubbed as with --stubs
  mockerface: warning: no hook for Shapes.Own (its result applies its own submodule K to a functor); it is stubbed as with --stubs
  mockerface: warning: no hook for Shapes.Inst(X).f : instance:int -> int (its argument instance clashes with a field); it raises Assert_failure when called
  mockerface: warning: no hook for Shapes.Poly(X).empty : 'a t (its type is polymorphic); it is a fixed dummy value
  mockerface: warning: no hook for Shapes.Only(X).Inner (a functor inside a functor); it is stubbed as with --stubs
  mockerface: warning: no value for Shapes.Errs(X).o : < m : int >; it raises Mockerface_runtime.Unconfigured when Shapes.Errs is applied, unless Mockerface_hooks__Shapes.Errs_.O is set first
  mockerface: warning: no hook for Shapes.opt : ?verbose:bool -> int -> int (its type names a shadowed identifier); it raises Assert_failure when called

The hook of the value part is Part, although the result of the functor Deep
has a submodule Part.

  $ echo 'let () = Mockerface_hooks__Shapes.Part.returns 1' > part.ml
  $ ocamlc -c -I shapes part.ml

The hook of a value of a closed object type has returns.

  $ echo 'let () = Mockerface_hooks__Shapes.Errs_.O.returns (object method m = 1 end)' > obj.ml
  $ ocamlc -c -I shapes obj.ml

The parameter of Shad has its module type declared once; Dep's second one
names the first.

  $ grep -E '^module type (Shad|Dep)_param' shapes/mockerface_hooks__Shapes.ml
  module type Shad_param1 = Map.OrderedType
  module type Dep_param1 = S

The hook of the value mockerface_runtime does not hide the runtime.

  $ grep '^module Mockerface_runtime' shapes/mockerface_hooks__Shapes.ml
  module Mockerface_runtime_ = struct
