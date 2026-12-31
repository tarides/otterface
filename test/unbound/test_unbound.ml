(* Unbound against the compiler. Each case is a candidate: mocks in
   dependency order, compiled as Check compiles them (-nostdlib, the real
   Stdlib alone besides the mocks), and maybe a unit, compiled against the
   mocks of a reference first, then against the candidate. The search's
   verdict is printed next to the compiler's. A candidate the search rejects
   must fail: a mock or the unit does not compile, or the unit resolves its
   names differently. A candidate it does not reject may fail too: the search
   only rejects what it can tell. *)

open Otterface_sig
open Otterface_outer

let cwd = Sys.getcwd ()
let stdlib_dir = Filename.concat cwd "stdlib"

let where =
  match Ocamlc.capture "ocamlc" [ "-where" ] with
  | 0, out -> String.trim out
  | _ -> failwith "ocamlc -where"

let real_stdlib =
  Mockdir.mkdir_p stdlib_dir;
  List.iter
    (fun f ->
      Mockdir.write
        (Filename.concat stdlib_dir f)
        (In_channel.with_open_bin (Filename.concat where f) In_channel.input_all))
    [ "stdlib.cmi"; "camlinternalFormatBasics.cmi" ];
  Mockdir.init_load_path [];
  List.assoc "Stdlib" (Mockdir.real_maps [] [])

let scope ?(opaque = []) mocks =
  {
    Unbound.mocks =
      List.map
        (fun (name, text) -> (name, Parse.interface (Lexing.from_string text)))
        mocks;
    real = [ ("Stdlib", Some real_stdlib); ("CamlinternalFormatBasics", None) ];
    opaque_units = opaque;
    stdlib = true;
  }

let count = ref 0

type outcome = Compiles of Walk.t option | Mock_fails | Unit_fails

(* The mocks, then the unit, in a directory of their own. *)
let compile mocks unit =
  incr count;
  let dir = Filename.concat cwd (Printf.sprintf "case%d" !count) in
  Mockdir.mkdir_p dir;
  let ocamlc =
    {
      Ocamlc.exe = "ocamlc";
      includes = [ stdlib_dir; dir ];
      opens = [];
      nostdlib = true;
      nopervasives = false;
    }
  in
  match
    List.iter
      (fun (name, text) ->
        let file = Filename.concat dir (Source.file_name name ^ ".mli") in
        Mockdir.write file text;
        Ocamlc.compile ~quiet:true ocamlc ~dir ~name file)
      mocks
  with
  | exception Ocamlc.Error _ -> Mock_fails
  | () -> (
      match unit with
      | None -> Compiles None
      | Some source -> (
          let base = Filename.concat dir "u" in
          Mockdir.write (base ^ ".ml") source;
          match
            Ocamlc.capture "ocamlc"
              [
                "-c";
                "-nocwd";
                "-nostdlib";
                "-no-alias-deps";
                "-w";
                "-a";
                "-I";
                stdlib_dir;
                "-I";
                dir;
                "-bin-annot";
                "-stop-after";
                "lambda";
                "-o";
                base;
                base ^ ".ml";
              ]
          with
          | 0, _ -> Compiles (Some (Walk.read (base ^ ".cmt")))
          | _ -> Unit_fails))

let wrong = ref false

let case ?opaque ?unit ?reference title candidate =
  let uses =
    match (unit, reference) with
    | Some _, Some reference -> (
        match compile reference unit with
        | Compiles (Some w) -> Some w
        | _ -> failwith (title ^ ": the reference does not compile"))
    | _ -> None
  in
  let verdict =
    Unbound.find (scope ?opaque candidate)
      ~uses:(match uses with Some w -> w.resolved | None -> [])
  in
  let outcome =
    match (compile candidate unit, uses) with
    | Compiles (Some w), Some r when w.fingerprint <> r.fingerprint ->
        "the unit resolves names differently"
    | Compiles _, _ -> "compiles"
    | Mock_fails, _ -> "a mock fails"
    | Unit_fails, _ -> "the unit fails"
  in
  if verdict <> None && outcome = "compiles" then wrong := true;
  Printf.printf "%s: %s; %s\n" title
    (match verdict with
    | Some what -> "rejected (" ^ what ^ ")"
    | None -> "not rejected")
    outcome

let () =
  case "a predefined type" [ ("B", "val x : int list option\ntype e = exn\n") ];
  case "a type of Stdlib" [ ("B", "val c : in_channel\n") ];
  case "Stdlib's alias to a unit with no mock" [ ("B", "val l : int List.t\n") ];
  case "Stdlib's alias to a mock"
    [ ("Stdlib__List", "type 'a t = 'a list\n"); ("B", "val l : int List.t\n") ];
  case "a type of another mock" [ ("A", "type t\n"); ("B", "val x : A.t\n") ];
  case "a type another mock does not declare"
    [ ("A", "type u\n"); ("B", "val x : A.t\n") ];
  case "a unit with no mock" [ ("B", "val x : Missing.t\n") ];
  case "a type of a submodule"
    [ ("B", "module M : sig type t end\nval x : M.t\n") ];
  case "a type a submodule does not declare"
    [ ("B", "module M : sig type u end\nval x : M.t\n") ];
  case "a functor's parameter"
    [ ("B", "module F (X : sig type t end) : sig val x : X.t end\n") ];
  case "a name an include may bind"
    [ ("B", "module type S = sig type u end\ninclude S\nval x : t\n") ];
  case "an unused alias to a unit with no mock"
    [ ("B", "module M = Missing\n") ];
  case "a used alias to a unit with no mock"
    [ ("B", "module M = Missing\nval x : M.t\n") ];
  case "a type of a module type"
    [ ("B", "module type S = sig type t end\nmodule X : S\nval x : X.t\n") ];
  case "a type a module type does not declare"
    [ ("B", "module type S = sig type u end\nmodule X : S\nval x : X.t\n") ];
  case "a type of an abstract module type"
    [ ("B", "module type S\nmodule X : S\nval x : X.t\n") ];
  case "recursive modules"
    [
      ( "B",
        "module rec M : sig type t val n : N.t end\n\
         and N : sig type t val m : M.t end\n" );
    ];
  case "a nonrecursive type"
    [ ("B", "type t = int\nmodule M : sig type nonrec t = t end\n") ];
  case "a class type"
    [ ("B", "class c : object method m : int end\nval f : #c -> int\n") ];
  case "a class type no item declares" [ ("B", "val f : #c -> int\n") ];
  case "a package type"
    [ ("B", "module type S = sig end\nval m : (module S)\n") ];
  case "a package type no item declares" [ ("B", "val m : (module S)\n") ];
  case "the left side of a with constraint"
    [
      ( "B",
        "module type S = sig type t end\n\
         module X : S with type t = int\n\
         val x : X.t\n" );
    ];
  case "the right side of a with constraint"
    [ ("B", "module type S = sig type t end\nmodule X : S with type t = u\n") ];
  case "a type declared after its use" [ ("B", "val x : t\ntype t\n") ];
  case "an extended type" [ ("A", "type t = ..\n"); ("B", "type A.t += C\n") ];
  case "an extended type no mock declares"
    [ ("A", "type u\n"); ("B", "type A.t += C\n") ];
  case "a local open" [ ("B", "module M : sig type t end\nval x : M.(t)\n") ];
  case "a substitution" [ ("B", "type t = int\ntype u := t\nval x : u\n") ];
  case "a value the unit uses" ~unit:"let n = A.v\n"
    ~reference:[ ("A", "val v : int\nval w : int\n") ]
    [ ("A", "val v : int\n") ];
  case "a value the unit uses, removed" ~unit:"let n = A.v\n"
    ~reference:[ ("A", "val v : int\nval w : int\n") ]
    [ ("A", "val w : int\n") ];
  case "a unit the unit uses, removed" ~unit:"let n = A.v\n"
    ~reference:[ ("A", "val v : int\n") ]
    [];
  case "a constructor of a type made abstract" ~unit:"let c = A.X\n"
    ~reference:[ ("A", "type t = X | Y\n") ]
    [ ("A", "type t\n") ];
  case "a field of a type made abstract" ~unit:"let g (x : A.r) = x.A.f\n"
    ~reference:[ ("A", "type r = { f : int }\n") ]
    [ ("A", "type r\n") ];
  case "a value through Stdlib's alias" ~unit:"let n = List.length []\n"
    ~reference:[ ("Stdlib__List", "val length : 'a list -> int\n") ]
    [ ("Stdlib__List", "val rev : 'a list -> 'a list\n") ];
  case "a value through the unit's own alias"
    ~unit:"module S = A.M\nlet n = S.v\n"
    ~reference:[ ("A", "module M : sig val v : int end\n") ]
    [ ("A", "module M : sig end\n") ];
  case "a type through an open" ~unit:"open A\nlet x : t = 1\n"
    ~reference:[ ("A", "type t = int\n") ]
    [ ("A", "") ];
  case "a constructor of an extensible type" ~unit:"let k = A.K\n"
    ~reference:[ ("A", "type t = ..\ntype t += K\n") ]
    [ ("A", "type t = ..\n") ];
  case "a module type the unit uses" ~unit:"module type T = A.S\n"
    ~reference:[ ("A", "module type S = sig end\n") ]
    [ ("A", "") ];
  case "a with module constraint, which adds components"
    [
      ("A", "module P : sig type t type extra end\n");
      ( "B",
        "module type S = sig module N : sig type t end end\n\
         module X : S with module N = A.P\n\
         val x : X.N.extra\n" );
    ];
  case "a value through a with module constraint" ~unit:"let n = B.X.N.v\n"
    ~reference:
      [
        ( "B",
          "module P : sig val v : int end\n\
           module type S = sig module N : sig end end\n\
           module X : S with module N = P\n" );
      ]
    [
      ( "B",
        "module P : sig val v : int end\n\
         module type S = sig module N : sig end end\n\
         module X : S with module N = P\n" );
    ];
  case "a name an include may bind in a submodule"
    [
      ( "B",
        "module type S = sig type t end\n\
         module M : sig include S end\n\
         val x : M.t\n" );
    ];
  case "a module an include may bind in a submodule"
    [
      ( "B",
        "module type S = sig module N : sig type t end end\n\
         module M : sig include S end\n\
         val x : M.N.t\n" );
    ];
  case "one of the library's own units" ~opaque:[ "Own" ]
    [ ("B", "val x : Own.t\n") ];
  case "an alias of itself" [ ("B", "module List = List\nval x : List.t\n") ];
  case "a package type in a local open"
    [
      ( "B",
        "module M : sig module type S = sig end end\nval m : M.((module S))\n"
      );
    ];
  case "module type of"
    [ ("A", "type t\n"); ("B", "module M : module type of A\nval x : M.t\n") ];
  case "a local open in a class type"
    [
      ( "B",
        "module M : sig type t end\n\
         class c : let open M in object method m : t end\n" );
    ];
  case "a module substitution"
    [ ("A", "type t\n"); ("B", "module M := A\nval x : M.t\n") ];
  case "the type of a class"
    [ ("B", "class c : object method m : int end\nval x : c\n") ];
  case "a class the unit instantiates, made a class type"
    ~unit:"let o = new A.c\n"
    ~reference:[ ("A", "class c : object method m : int end\n") ]
    [ ("A", "class type c = object method m : int end\n") ];
  case "a class type the unit names" ~unit:"let f (x : #A.c) = x#m\n"
    ~reference:[ ("A", "class c : object method m : int end\n") ]
    [ ("A", "class type c = object method m : int end\n") ];
  case "a class type the unit names, removed" ~unit:"let f (x : #A.c) = x#m\n"
    ~reference:[ ("A", "class c : object method m : int end\n") ]
    [ ("A", "") ];
  case "a type pattern" ~unit:"let f = function #A.t -> 1\n"
    ~reference:[ ("A", "type t = [ `X | `Y ]\n") ]
    [ ("A", "") ];
  if !wrong then begin
    prerr_endline "a candidate the search rejects compiles";
    exit 1
  end
