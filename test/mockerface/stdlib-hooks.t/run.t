Hooks for every Stdlib interface compile, except Stdlib and
CamlinternalFormatBasics, which the hooks depend on. The items with no hook
(operators, polymorphic values) and the values with no dummy are named.

  $ W=$(ocamlc -where)
  $ n=0; for f in $W/stdlib__*.cmi $W/camlinternal*.cmi; do
  >   b=$(basename $f .cmi)
  >   [ $b = camlinternalFormatBasics ] && continue
  >   n=$((n+1))
  >   mockerface --hooks $f -o h/$b 2>> warnings || echo "fails: $b"
  > done; echo "$n hook modules compiled"
  69 hook modules compiled
  $ cat warnings
  mockerface: warning: no value for Stdlib__Bytes.empty : bytes; it raises Assert_failure when Stdlib__Bytes is initialised, unless Mockerface_hooks__Stdlib__Bytes.Empty.value is set first
  mockerface: warning: no value for Stdlib__BytesLabels.empty : bytes; it raises Assert_failure when Stdlib__BytesLabels is initialised, unless Mockerface_hooks__Stdlib__BytesLabels.Empty.value is set first
  mockerface: warning: no value for Stdlib__Format.stdbuf : Buffer.t; it raises Assert_failure when Stdlib__Format is initialised, unless Mockerface_hooks__Stdlib__Format.Stdbuf.value is set first
  mockerface: warning: no hook for Stdlib__Format.Args.( @ ) : ('a, 'r1) t -> ('r1, 'r2) t -> ('a, 'r2) t (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Gc.Memprof.null_tracker : ('minor, 'major) tracker (its type is polymorphic); it is a fixed dummy value
  mockerface: warning: no value for Stdlib__In_channel.stdin : t; it raises Assert_failure when Stdlib__In_channel is initialised, unless Mockerface_hooks__Stdlib__In_channel.Stdin.value is set first
  mockerface: warning: no value for Stdlib__MoreLabels.Map.Make(Ord).empty : 'a t; it raises Assert_failure when Stdlib__MoreLabels.Map.Make is applied
  mockerface: warning: no value for Stdlib__MoreLabels.Set.Make(Ord).empty : t; it raises Assert_failure when Stdlib__MoreLabels.Set.Make is applied
  mockerface: warning: no hook for Stdlib__Option.none : 'a option (its type is polymorphic); it is a fixed dummy value
  mockerface: warning: no hook for Stdlib__Option.Syntax.( let* ) : 'a option -> ('a -> 'b option) -> 'b option (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Option.Syntax.( and* ) : 'a option -> 'b option -> ('a * 'b) option (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Option.Syntax.( let+ ) : 'a option -> ('a -> 'b) -> 'b option (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Option.Syntax.( and+ ) : 'a option -> 'b option -> ('a * 'b) option (an operator); it raises Assert_failure when called
  mockerface: warning: no value for Stdlib__Out_channel.stdout : t; it raises Assert_failure when Stdlib__Out_channel is initialised, unless Mockerface_hooks__Stdlib__Out_channel.Stdout.value is set first
  mockerface: warning: no value for Stdlib__Out_channel.stderr : t; it raises Assert_failure when Stdlib__Out_channel is initialised, unless Mockerface_hooks__Stdlib__Out_channel.Stderr.value is set first
  mockerface: warning: no hook for Stdlib__Printf.Args.( @ ) : ('a, 'r1) t -> ('r1, 'r2) t -> ('a, 'r2) t (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Result.Syntax.( let* ) : ('a, 'e) result -> ('a -> ('b, 'e) result) -> ('b, 'e) result (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Result.Syntax.( and* ) : ('a, 'e) result -> ('b, 'e) result -> ('a * 'b, 'e) result (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Result.Syntax.( let+ ) : ('a, 'e) result -> ('a -> 'b) -> ('b, 'e) result (an operator); it raises Assert_failure when called
  mockerface: warning: no hook for Stdlib__Result.Syntax.( and+ ) : ('a, 'e) result -> ('b, 'e) result -> ('a * 'b, 'e) result (an operator); it raises Assert_failure when called
  mockerface: warning: no value for Stdlib__Sys.Immediate64.Make(Immediate)(Non_immediate).repr : t repr; it raises Assert_failure when Stdlib__Sys.Immediate64.Make(Immediate) is applied
  mockerface: warning: no hook for CamlinternalFormat.Args.( @ ) : ('a, 'r1) t -> ('r1, 'r2) t -> ('a, 'r2) t (an operator); it raises Assert_failure when called
