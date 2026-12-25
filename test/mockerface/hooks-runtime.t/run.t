Directories of hooks share one runtime, so that they link into one program
with one sequence of calls. A run given -I on a directory holding
mockerface_runtime.cmi compiles against it and writes none.

  $ cat > baz.mli <<'EOF'
  > type handle
  > val open_ : string -> handle
  > EOF
  $ cat > bar.mli <<'EOF'
  > val use : Baz.handle -> int
  > EOF
  $ mockerface --hooks baz.mli -o d1
  $ mockerface --hooks -I d1 bar.mli -o d2
  $ ls d2
  bar.cmi
  bar.cmo
  bar.ml
  bar.mli
  mockerface_hooks__Bar.cmi
  mockerface_hooks__Bar.cmo
  mockerface_hooks__Bar.ml
  $ cat d2/.mockerface
  bar.mli
  bar.cmi
  bar.ml
  bar.cmo
  mockerface_hooks__Bar.ml
  mockerface_hooks__Bar.cmi
  mockerface_hooks__Bar.cmo

The two directories link, d1 first; seq orders calls across both.

  $ cat > test.ml <<'EOF'
  > module Baz_hooks = Mockerface_hooks__Baz
  > module Bar_hooks = Mockerface_hooks__Bar
  > let () =
  >   Baz_hooks.Open_.returns (Baz_hooks.mock_handle 1);
  >   Bar_hooks.Use.returns 2;
  >   let h = Baz.open_ "x" in
  >   ignore (Bar.use h);
  >   let [ o ] = Baz_hooks.Open_.calls () and [ u ] = Bar_hooks.Use.calls () in
  >   Printf.printf "open_ #%d, use #%d, of its handle: %b\n" o.seq u.seq (u.arg1 = h)
  > EOF
  $ ocamlc -w -a -I d1 -I d2 d1/mockerface_runtime.cmo d1/mockerface_hooks__Baz.cmo \
  >   d1/baz.cmo d2/mockerface_hooks__Bar.cmo d2/bar.cmo test.ml -o test.byte
  $ ./test.byte
  open_ #1, use #2, of its handle: true

Natively from their sources (in copies: compiling the runtime's source
again without -no-keep-locs changes its digest, and mockerface would then
refuse it).

  $ cp -r d1 n1 && cp -r d2 n2
  $ ocamlopt -w -a -I n1 -I n2 n1/mockerface_runtime.ml n1/mockerface_hooks__Baz.ml \
  >   n1/baz.ml n2/mockerface_hooks__Bar.ml n2/bar.ml test.ml -o test.exe
  $ ./test.exe
  open_ #1, use #2, of its handle: true

Every .cmi is compiled without locations: its digest does not depend on
where it was written, so d2, made with -I d1, also links with e1, made from
the same input under another path.

  $ mockerface --hooks baz.mli -o ./e1
  $ for f in d1/*.cmi; do cmp -s $f e1/${f#d1/} || echo "$f differs"; done
  $ ocamlc -w -a -I e1 -I d2 e1/mockerface_runtime.cmo e1/mockerface_hooks__Baz.cmo \
  >   e1/baz.cmo d2/mockerface_hooks__Bar.cmo d2/bar.cmo test.cmo -o e1.byte
  $ ./e1.byte
  open_ #1, use #2, of its handle: true

A runtime that is not this mockerface's is refused before anything is
written.

  $ echo 'let extra = 0' >> e1/mockerface_runtime.ml
  $ ocamlc -c -no-keep-locs e1/mockerface_runtime.ml
  $ { mockerface --hooks -I e1 bar.mli -o d3; echo "exit $?"; } 2>&1 | tr '\\' /
  mockerface: error: `e1/mockerface_runtime.cmi` is not this mockerface's runtime (another version, edited, or compiled without -no-keep-locs); regenerate `e1` or drop `-I e1`
  exit 1
  $ test -e d3 || echo "no d3"
  no d3

Two directories made without -I each hold a runtime: they do not link
together.

  $ printf 'val n : unit -> int\n' > qux.mli
  $ mockerface --hooks qux.mli -o d4
  $ ocamlc -I d1 -I d4 d1/mockerface_runtime.cmo d1/mockerface_hooks__Baz.cmo d1/baz.cmo \
  >   d4/mockerface_runtime.cmo d4/mockerface_hooks__Qux.cmo d4/qux.cmo -o both.byte
  File "_none_", line 1:
  Error:  Duplicated implementations:
           Multiple definitions of module Mockerface_runtime in files d1/mockerface_runtime.cmo,
           d4/mockerface_runtime.cmo
  [2]

A second run into d1 rewrites its runtime, also when -I names d1 itself, and
d2 still links against it.

  $ mockerface --hooks -I d1 baz.mli -o d1
  $ ls d1/mockerface_runtime.cmi
  d1/mockerface_runtime.cmi
  $ ocamlc -w -a -I d1 -I d2 d1/mockerface_runtime.cmo d1/mockerface_hooks__Baz.cmo \
  >   d1/baz.cmo d2/mockerface_hooks__Bar.cmo d2/bar.cmo test.cmo -o again.byte
  $ ./again.byte
  open_ #1, use #2, of its handle: true

A run into d1 without --hooks removes the runtime it wrote: d2 no longer
links.

  $ mockerface --stubs baz.mli -o d1
  $ ls d1 | grep mockerface_runtime
  [1]
  $ ocamlc -I d1 -I d2 d1/mockerface_runtime.cmo d1/mockerface_hooks__Baz.cmo \
  >   d1/baz.cmo d2/mockerface_hooks__Bar.cmo d2/bar.cmo test.cmo -o test.byte
  File "_none_", line 1:
  Error: Cannot find file d1/mockerface_hooks__Baz.cmo
  [2]
