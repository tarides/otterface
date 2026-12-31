Mocks that reach each other through Stdlib's aliases are ordered by them:
List mentions Seq.t, which is Stdlib__Seq, so Stdlib__Seq comes first.

  $ cat > foo.mlo <<'EOF'
  > module Stdlib__List : sig
  >   val to_seq : 'a list -> 'a Seq.t
  > end
  > module Stdlib__Seq : sig
  >   type 'a t = unit -> 'a node
  >   and +'a node = Nil | Cons of 'a * 'a t
  > end
  > EOF
  $ cat > foo.ml <<'EOF'
  > let n = match List.to_seq [ 1 ] () with Seq.Nil -> 0 | Seq.Cons _ -> 1
  > EOF
  $ mockerface foo.mlo -o mocks
  $ mkdir real && cp "$OCAML_WHERE/stdlib.cmi" "$OCAML_WHERE/camlinternalFormatBasics.cmi" real/
  $ ocamlc -c -nostdlib -nocwd -I real -I mocks foo.ml && echo sound
  sound

A dune-style wrapped library: the alias module and its members.

  $ cat > lib.mlo <<'EOF'
  > module Mylib__Helper : sig val x : int end
  > module Mylib : sig module Helper = Mylib__Helper end
  > EOF
  $ printf 'let y = Mylib.Helper.x + Helper.x\n' > user.ml
  $ mockerface --stubs lib.mlo -o wrapped
  $ ocamlc -c -no-alias-deps -I wrapped -open Mylib user.ml && echo sound
  sound

-I makes another library visible to the mocks.

  $ mkdir dep && printf 'type t = int\n' > dep/other.mli && ocamlc -c dep/other.mli
  $ printf 'module Bar : sig val v : Other.t end\n' > bar.mlo
  $ mockerface bar.mlo -o without 2>&1 | grep -m1 Error
  Error: Unbound module Other
  $ mockerface -I dep bar.mlo -o with && echo ok
  ok

A compiler of another version is refused. The fake compiler is an OCaml
program, which Windows can run, and the version the tool was built with is
printed as VERSION, so that the test passes with any OCaml 5.5.x.

  $ printf 'let () = print_endline "4.14.0"\n' > fake.ml
  $ ocamlc -o fake.exe fake.ml
  $ { mockerface --ocamlc ./fake.exe foo.mlo -o out; echo "exit $?"; } 2>&1 |
  >   tr -d '\r' | sed -e "s/OCaml $OCAML_VERSION\$/OCaml VERSION/" \
  >     -e 's/error: .*fake\.exe -version/error: FAKE -version/'
  mockerface: error: FAKE -version printed "4.14.0", but mockerface was built with OCaml VERSION
  exit 1

A warning that the compiler prints before its version is not read as the
version.

  $ OCAMLPARAM='foo=1,_' mockerface foo.mlo -o warned 2> /dev/null && echo ok
  ok

A compiler that cannot be started is named. Where the system starts a
process by forking, the failure is the child's exit status; the message
then ends with -version.

  $ { mockerface --ocamlc ./no-such-ocamlc foo.mlo -o out; echo "exit $?"; } 2>&1 |
  >   tr -d '\r' | sed -e 's/\(cannot run [^ :]*\).*/\1/'
  mockerface: error: cannot run ./no-such-ocamlc
  exit 1

An argument holding a space reaches the compiler whole, since no shell
starts it.

  $ mkdir 'dep dir' && cp dep/other.mli 'dep dir/' && ocamlc -c 'dep dir/other.mli'
  $ mockerface --stubs -I 'dep dir' bar.mlo -o 'out dir' && ls 'out dir'
  bar.cmi
  bar.cmo
  bar.ml
  bar.mli

--open: the .mli files of a dune wrapped library refer to their siblings by
their short names.

  $ mkdir wrapped_src
  $ printf 'type t = int\n' > wrapped_src/mylib__Helper.mli
  $ printf 'val y : Helper.t\n' > wrapped_src/mylib__User.mli
  $ printf 'module Helper = Mylib__Helper\nmodule User = Mylib__User\n' > wrapped_src/mylib.mli
  $ mockerface wrapped_src/mylib__User.mli wrapped_src/mylib__Helper.mli wrapped_src/mylib.mli -o no_open 2>&1 | grep -m1 Error
  Error: Unbound module Helper
  $ mockerface --open Mylib --stubs wrapped_src/mylib__User.mli wrapped_src/mylib__Helper.mli wrapped_src/mylib.mli -o with_open && echo ok
  ok

Mocks are compiled without the current directory on the load path (the
compiler would search it first): a real bar.cmi here does not stand in for
the mock of Bar.

  $ mkdir cwd && cd cwd
  $ printf 'type t = string\n' > bar.mli && ocamlc -c bar.mli
  $ cat > deps.mlo <<'EOF'
  > module Bar : sig type t = int end
  > module Baz : sig val v : Bar.t end
  > EOF
  $ printf 'let n = Baz.v + 1\n' > user.ml
  $ mockerface deps.mlo -o mocks
  $ ocamlc -c -nocwd -I mocks user.ml && echo sound
  sound

--version prints the release.

  $ mockerface --version
  0.1.3
