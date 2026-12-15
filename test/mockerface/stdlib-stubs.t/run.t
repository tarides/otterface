Failing stubs for every Stdlib interface compile against it. The values no
dummy can be built for are listed: abstract types of other units (channels,
Buffer.t, Map.Make(Ord).t re-exported by MoreLabels), a GADT constructor
whose result type is abstract (Sys.Immediate64.repr), and bytes. Those inside
a functor raise when it is applied, not at startup.

  $ W=$(ocamlc -where)
  $ n=0; for f in $W/stdlib.cmi $W/stdlib__*.cmi $W/camlinternal*.cmi; do
  >   b=$(basename $f .cmi); n=$((n+1))
  >   mockerface --stubs $f -o s/$b 2>> warnings || echo "fails: $b"
  > done; echo "$n stub modules compiled"
  71 stub modules compiled
  $ cat warnings
  mockerface: warning: no value for Stdlib__Bytes.empty : bytes; it raises Assert_failure when Stdlib__Bytes is initialised
  mockerface: warning: no value for Stdlib__BytesLabels.empty : bytes; it raises Assert_failure when Stdlib__BytesLabels is initialised
  mockerface: warning: no value for Stdlib__Format.stdbuf : Buffer.t; it raises Assert_failure when Stdlib__Format is initialised
  mockerface: warning: no value for Stdlib__In_channel.stdin : t; it raises Assert_failure when Stdlib__In_channel is initialised
  mockerface: warning: no value for Stdlib__MoreLabels.Map.Make(Ord).empty : 'a t; it raises Assert_failure when Stdlib__MoreLabels.Map.Make is applied
  mockerface: warning: no value for Stdlib__MoreLabels.Set.Make(Ord).empty : t; it raises Assert_failure when Stdlib__MoreLabels.Set.Make is applied
  mockerface: warning: no value for Stdlib__Out_channel.stdout : t; it raises Assert_failure when Stdlib__Out_channel is initialised
  mockerface: warning: no value for Stdlib__Out_channel.stderr : t; it raises Assert_failure when Stdlib__Out_channel is initialised
  mockerface: warning: no value for Stdlib__Sys.Immediate64.Make(Immediate)(Non_immediate).repr : t repr; it raises Assert_failure when Stdlib__Sys.Immediate64.Make(Immediate) is applied
