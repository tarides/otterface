Arguments in a file (-args, -args0) are read as the compiler reads them.

  $ printf 'val x : int\nval unused : int\n' > bar.mli
  $ ocamlc -c bar.mli
  $ printf 'let y = Bar.x\n' > foo.ml
  $ printf -- '-I\n.\nfoo.ml\n' > args
  $ otterface -- ocamlc -c -args args
  module Bar : sig val x : int end
  $ printf -- '-I\0.\0foo.ml\0' > args0
  $ otterface -- ocamlc -c -args0 args0
  module Bar : sig val x : int end

An argument holding a space reaches the compiler whole, since no shell
starts it: here a directory, the source, and the work directory (under
TMPDIR, or TEMP on Windows), on the load path of every check.

  $ mkdir 'dep dir' 'src dir' 'tmp dir'
  $ printf 'val x : int\nval unused : int\n' > 'dep dir/baz.mli'
  $ ocamlc -c 'dep dir/baz.mli'
  $ printf 'let y = Baz.x\n' > 'src dir/qux.ml'
  $ TMPDIR='tmp dir' TEMP='tmp dir' otterface -- ocamlc -c -I 'dep dir' 'src dir/qux.ml'
  module Baz : sig val x : int end

A warning that the compiler prints is not read as part of its answers
(-version, -where).

  $ OCAMLPARAM='foo=1,_' otterface -- ocamlc -c -I . foo.ml 2> /dev/null
  module Bar : sig val x : int end

--version prints the release.

  $ otterface --version
  0.1.3
