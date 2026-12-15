Failing stubs for every Stdlib interface compile against it. The values no
dummy can be built for are listed: GADTs (Bigarray kinds and layouts,
Sys.Immediate64.repr), abstract types of other units (channels,
Buffer.t, Map.Make(Ord).t re-exported by MoreLabels), and bytes.

  $ W=$(ocamlc -where)
  $ n=0; for f in $W/stdlib.cmi $W/stdlib__*.cmi $W/camlinternal*.cmi; do
  >   b=$(basename $f .cmi); n=$((n+1))
  >   mockerface --stubs $f -o s/$b 2>> warnings || echo "fails: $b"
  > done; echo "$n stub modules compiled"
  71 stub modules compiled
  $ sed 's/; it raises.*//' warnings
  mockerface: warning: no value for Stdlib__Bigarray.float16 : (float, float16_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.float32 : (float, float32_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.float64 : (float, float64_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.complex32 : (Complex.t, complex32_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.complex64 : (Complex.t, complex64_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int8_signed : (int, int8_signed_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int8_unsigned : (int, int8_unsigned_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int16_signed : (int, int16_signed_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int16_unsigned : (int, int16_unsigned_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int : (int, int_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int32 : (int32, int32_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.int64 : (int64, int64_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.nativeint : (nativeint, nativeint_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.char : (char, int8_unsigned_elt) kind
  mockerface: warning: no value for Stdlib__Bigarray.c_layout : c_layout layout
  mockerface: warning: no value for Stdlib__Bigarray.fortran_layout : fortran_layout layout
  mockerface: warning: no value for Stdlib__Bytes.empty : bytes
  mockerface: warning: no value for Stdlib__BytesLabels.empty : bytes
  mockerface: warning: no value for Stdlib__Format.stdbuf : Buffer.t
  mockerface: warning: no value for Stdlib__In_channel.stdin : t
  mockerface: warning: no value for Stdlib__MoreLabels.Map.Make(Ord).empty : 'a t
  mockerface: warning: no value for Stdlib__MoreLabels.Set.Make(Ord).empty : t
  mockerface: warning: no value for Stdlib__Out_channel.stdout : t
  mockerface: warning: no value for Stdlib__Out_channel.stderr : t
  mockerface: warning: no value for Stdlib__Sys.Immediate64.Make(Immediate)(Non_immediate).repr : t repr
