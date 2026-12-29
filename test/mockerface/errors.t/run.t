Each error names its cause and exits with status 1.

  $ cat > top.mlo <<'EOF'
  > module A : sig val x : int end
  > val y : int
  > EOF
  $ mockerface top.mlo -o out
  mockerface: error: top.mlo:2: only `module X : sig ... end` items are allowed at the top level of a .mlo
  [1]
  $ printf 'class c : object end\n' > cls.mli
  $ mockerface --stubs cls.mli -o out
  mockerface: error: Cls.c: classes are not supported
  [1]
  $ printf 'val x : int\n' > a.mli
  $ printf 'module A : sig val x : int end\n' > twice.mlo
  $ mockerface a.mli twice.mlo -o out
  mockerface: error: module A is given twice (a.mli and twice.mlo)
  [1]
  $ printf 'module A : sig val x : B.t end\nmodule B : sig type t = A.t end\n' > cycle.mlo
  $ mockerface cycle.mlo -o out
  mockerface: error: dependency cycle: A -> B -> A
  [1]
  $ mockerface bar.txt -o out
  mockerface: error: bar.txt: unsupported input ".txt" (expected .mlo, .mli or .cmi)
  [1]
  $ printf 'module A : sig val x : end\n' > syntax.mlo
  $ mockerface syntax.mlo -o out
  File "syntax.mlo", line 1, characters 23-26:
  Error: Syntax error
  [1]
  $ printf 'module rec A : sig val x : int end and B : sig val f : unit -> int end\n' > recval.mli
  $ mockerface --stubs recval.mli -o out
  mockerface: error: Recval.A: recursive modules with items other than functions are not supported
  [1]

A module type that cannot be expanded has no stub.

  $ printf 'module type S\nmodule M : S\n' > abs.mli
  $ mockerface --stubs abs.mli -o out
  mockerface: error: Abs.M: module type S cannot be expanded
  [1]

A .cmi that refers to a class type hidden by a later declaration of the
same name, as #c, has no source form: a type can be renamed by a
substitution, but #c cannot.

  $ cat > hc.mli <<'EOF'
  > class type c = object method m : int end
  > module type S = sig val x : #c -> unit end
  > module N : sig class type c = object end include S end
  > EOF
  $ mkdir lib && ocamlc -c hc.mli 2>/dev/null && mv hc.cmi lib/
  $ mockerface lib/hc.cmi -o out
  mockerface: error: type c is hidden by N.c but referred to after it as #c, which no source text can express
  [1]

Nor can a class so hidden and referred to as a class type, a type with a
constraint (the compiler refuses its destructive substitution), or a type
re-exported with its definition after it (a re-export does not look
through the abbreviation that would rename it).

  $ cat > hk.mli <<'EOF'
  > class c : object method m : int end
  > module type S = sig class d : c end
  > module N : sig class c : object end include S end
  > EOF
  $ cat > hn.mli <<'EOF'
  > type ('a, 'b) t constraint 'a = < .. >
  > module type S = sig val f : (< m : int >, string) t -> int end
  > module N : sig type ('a, 'b) t include S end
  > EOF
  $ cat > hr.mli <<'EOF'
  > type t = A | B
  > module type S = sig type u = t = A | B val v : u end
  > module N : sig type t include S end
  > EOF
  $ for f in hk hn hr; do ocamlc -c $f.mli 2>/dev/null && mv $f.cmi lib/; done
  $ for f in hk hn hr; do mockerface lib/$f.cmi -o out; done
  mockerface: error: class type c is hidden by N.c but referred to after it as c, which no source text can express
  mockerface: error: type t, which has a constraint, is hidden by N.t but referred to after it, and no destructive substitution can rename it
  mockerface: error: type t is hidden by N.t, but type u re-exports it with its definition after it, which no source text can express
  [1]

A ppx or -pp hands the compiler an AST, whose names need not be
identifiers. A value no source can name is dropped: no unit can use it,
and the real interface still satisfies the mock.

  $ binary_ast 'a b' ab.mli && ocamlc -c ab.mli
  $ mockerface ab.cmi -o out
  $ grep val out/ab.mli || echo no value
  no value

Any other item no source can name makes the printed text unparseable, and
the input is refused.

  $ binary_ast -type 'a b' abt.mli && ocamlc -c abt.mli
  $ mockerface abt.cmi -o out
  mockerface: error: abt.cmi: this interface printed as source that does not parse (line 1: type a b): a name in it may have no source form (made by a ppx or -pp), or this is a bug; please report it
  [1]

An input is never overwritten by its mock.

  $ printf '(* keep *)\nval x : int\n' > keep.mli
  $ { mockerface keep.mli -o .; echo "exit $?"; } 2>&1 | tr '\\' /
  mockerface: error: ./keep.mli would be overwritten by its mock
  exit 1
  $ cat keep.mli
  (* keep *)
  val x : int

A .mli must be named after a module.

  $ printf 'val x : int\n' > a.b.mli
  $ mockerface a.b.mli -o out
  mockerface: error: a.b.mli: "A.b" is not a valid module name
  [1]

--stubs and --hooks are exclusive. Hooks are refused for the units they
need themselves, and for mockerface's own names.

  $ mockerface --stubs --hooks a.mli -o out
  Usage: mockerface [--help] [OPTION]… INPUT…
  mockerface: --stubs and --hooks cannot be given together
  [124]
  $ cp "$OCAML_WHERE/stdlib.cmi" .
  $ mockerface --hooks stdlib.cmi -o out
  mockerface: error: Stdlib (stdlib.cmi) cannot be given hooks: the hooks depend on it
  [1]
  $ printf 'val n : int\n' > mockerface_runtime.mli
  $ mockerface --hooks mockerface_runtime.mli -o out
  mockerface: error: Mockerface_runtime (mockerface_runtime.mli) cannot be given hooks: the name is mockerface's own
  [1]
  $ printf 'val n : int\n' > mockerface_hooks__A.mli
  $ mockerface --hooks mockerface_hooks__A.mli -o out
  mockerface: error: Mockerface_hooks__A (mockerface_hooks__A.mli) cannot be given hooks: the name is mockerface's own
  [1]
  $ printf 'module Mockerface_runtime : sig val x : int end\n' > sub.mli
  $ mockerface --hooks sub.mli -o out
  mockerface: error: Sub.Mockerface_runtime: the name is mockerface's own
  [1]
