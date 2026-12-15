  $ otterface
  Usage: otterface [--help] [--mock-stdlib] [-o FILE] [--verbose] [OPTION]…
         COMMAND…
  otterface: required argument COMMAND is missing
  [124]
  $ otterface -- 
  Usage: otterface [--help] [--mock-stdlib] [-o FILE] [--verbose] [OPTION]…
         COMMAND…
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

A compiler of another version is refused.

  $ cat > fake <<'EOF'
  > #!/bin/sh
  > echo 4.14.0
  > EOF
  $ chmod +x fake
  $ otterface -- ./fake -c foo.ml
  otterface: error: $TESTCASE_ROOT/fake -version printed "4.14.0", but otterface was built with OCaml 5.5.2
  [1]
