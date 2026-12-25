(** The runtime of the hooks, [mockerface_runtime.ml]: the call counter and the
    state of every hook. One copy serves every directory of hooks linked into a
    program. *)

val name : string
(** ["Mockerface_runtime"] *)

val file_name : string
(** ["mockerface_runtime"], the base name of its files. *)

val compile : ?quiet:bool -> Otterface_sig.Ocamlc.t -> dir:string -> unit
(** [compile ocamlc ~dir] writes [mockerface_runtime.ml] into [dir] and compiles
    it there without [-open] or extra [-I], and without locations, as
    [Ocamlc.compile] compiles every file ([-no-keep-locs]): its digest depends
    only on its text and the compiler. Raises [Ocamlc.Error]. *)

val crc : string -> Digest.BLAKE128.t
(** [crc cmi]: the digest of the interface in the [.cmi] file [cmi]. *)

val expected_crc : Otterface_sig.Ocamlc.t -> Digest.BLAKE128.t
(** The digest of this mockerface's runtime, compiled in a scratch directory. *)
