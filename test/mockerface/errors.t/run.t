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
