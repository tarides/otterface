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

--version prints the release.

  $ otterface --version
  0.1.2
