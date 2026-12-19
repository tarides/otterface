  $ otterface
  Usage: otterface [--help] [OPTION]… COMMAND…
  otterface: required argument COMMAND is missing
  [124]
  $ otterface -- 
  Usage: otterface [--help] [OPTION]… COMMAND…
  otterface: required argument COMMAND is missing
  [124]
  $ printf 'let x = 1\n' > foo.ml
  $ otterface -- ocamlc -c -ppx ./ppx foo.ml
  otterface: error: the command runs a preprocessor (-pp or -ppx); give otterface the command that compiles the preprocessed file instead (dune: -impl foo.pp.ml)
  [1]
  $ otterface -- ocamlc -c foo.mli
  otterface: error: foo.mli is an interface; otterface needs an implementation
  [1]
  $ otterface -- ocamlc -c
  otterface: error: the command compiles no implementation source
  [1]
  $ otterface -- ocamlc -c foo.ml foo.ml
  otterface: error: the command compiles several sources; give it one
  [1]
  $ otterface -- ocamlc -c bar.txt
  otterface: error: bar.txt: not an OCaml implementation source (.ml)
  [1]
  $ otterface -- no-such-ocamlc -c foo.ml
  otterface: error: cannot find the compiler no-such-ocamlc in PATH
  [1]

Several commands make a library: each compiles another unit, with the same
compiler.

  $ printf 'let y = 2\n' > baz.ml
  $ otterface -- ocamlc -c foo.ml --
  otterface: error: an empty command between --
  [1]
  $ otterface -- ocamlc -c foo.ml -- ocamlc -c -o foo.cmo foo.ml
  otterface: error: two commands compile the unit Foo
  [1]
  $ otterface -- ocamlc -c foo.ml -- ocamlc.byte -c baz.ml 2>&1 |
  >   tr -d '\r' | tr '\\' / | sed -e 's|[^ ]*/||g' -e 's/\.exe//g'
  otterface: error: the commands run different compilers: ocamlc and ocamlc.byte

The commands of a library must see the same interface of each unit.

  $ mkdir a b
  $ printf 'val x : int\n' > a/ext.mli
  $ printf 'val x : int\nval y : int\n' > b/ext.mli
  $ ocamlc -c a/ext.mli && ocamlc -c b/ext.mli
  $ printf 'let u = Ext.x\n' > u1.ml
  $ printf 'let v = Ext.x\n' > u2.ml
  $ { otterface -- ocamlc -c -I a u1.ml -- ocamlc -c -I b u2.ml; echo "exit $?"; } 2>&1 | tr '\\' /
  otterface: error: the commands see two interfaces of Ext: a/ext.cmi and b/ext.cmi
  exit 1

The command must succeed.

  $ printf 'let x = Missing.x\n' > bad.ml
  $ otterface -- ocamlc -c bad.ml
  otterface: error: the unit does not compile as given:
  File "bad.ml", line 1, characters 8-15:
  1 | let x = Missing.x
              ^^^^^^^
  Error: Unbound module Missing
  Hint:    Did you mean Parsing?
  [1]

A compiler of another version is refused. The fake compiler is an OCaml
program, which Windows can run, and the version the tool was built with is
printed as VERSION, so that the test passes with any OCaml 5.5.x.

  $ printf 'let () = print_endline "4.14.0"\n' > fake.ml
  $ ocamlc -o fake.exe fake.ml
  $ { otterface -- ./fake.exe -c foo.ml; echo "exit $?"; } 2>&1 |
  >   tr -d '\r' | sed -e "s/OCaml $OCAML_VERSION\$/OCaml VERSION/" \
  >     -e 's/error: .*fake\.exe -version/error: FAKE -version/'
  otterface: error: FAKE -version printed "4.14.0", but otterface was built with OCaml VERSION
  exit 1
