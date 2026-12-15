The command runs as given: without -nocwd, the compiler searches the
current directory, so bar.cmi needs no -I here.

  $ printf 'val x : int\nval unused : int\n' > bar.mli
  $ ocamlc -c bar.mli
  $ printf 'let y = Bar.x\n' > foo.ml
  $ otterface -- ocamlc -c foo.ml
  module Bar : sig val x : int end

With -nocwd, it does not.

  $ otterface -- ocamlc -c -nocwd foo.ml 2>&1 | head -1
  otterface: error: the unit does not compile as given:
