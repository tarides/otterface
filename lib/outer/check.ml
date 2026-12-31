open Otterface_sig

type mode = Default | Full

(* A unit of the library (a library of one unit when its outerface is
   inferred alone). *)
type unit_ = { cmd : Command.t; reference : Walk.t }

type t = {
  units : unit_ list;  (** In build order. *)
  exe : string;
  mode : mode;
  stdlib : string;
      (** The directory of [stdlib.cmi]: the real one and
          [camlinternalFormatBasics.cmi] by default, their mocks with [Full]. *)
  visible : string;  (** The other mocks. *)
  hidden_dir : string;  (** The mocks of the units only [-H] provides. *)
  out : string;
      (** Where a check compiles the units ([work/check]); for a library, on the
          load path after the mocks. *)
  mockdir : Mockdir.t;
  nopervasives : bool;
      (** The commands see no Stdlib: the mocks do not open it. *)
  env : Env.t Lazy.t;
  stdlib_map : (string * Parsetree.signature) list Lazy.t;
  memo : (string, bool) Hashtbl.t;
  uses : (Walk.space * string list) list;
      (** The names the units resolve into other units ({!Walk.t.resolved}). *)
  matched : (string, int * (unit, string) result) Hashtbl.t;
      (** Whether each real interface matched its mock, and the compilation of
          the mock it was matched against ({!Mockdir.compilation}). *)
  mutable search : bool;
      (** Whether {!check} searches for unbound names: until {!diagnose} finds
          the search wrong. *)
  mutable checks : int;
  mutable rejected : int;
      (** The checks whose candidate leaves a name unbound ({!Unbound}). *)
  interfaces : (string * string) list;
      (** Units whose interface is written by hand ([--interface]): unit, file.
      *)
}

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

let real_units = function
  | Default -> [ "Stdlib"; "CamlinternalFormatBasics" ]
  | Full -> []

(* The compiler arguments for the unit's [.mli] and [.ml], with [load] as the
   load path, writing into [out]. The [.ml] goes as far as translation, which
   looks up values by name that no source mentions (Lazy.force needs
   CamlinternalLazy.force_lazy_block): the .mlo must let the unit compile, not
   only type-check. *)
let unit_commands (cmd : Command.t) ~nocwd ~load ~out =
  let base = Filename.concat out (Source.file_name cmd.name) in
  let common =
    [ "-c" ] @ cmd.flags @ load
    @ List.concat_map (fun m -> [ "-open"; m ]) cmd.opens
    @ (if nocwd then [ "-nocwd" ] else [])
    @ [ "-bin-annot"; "-w"; "-a"; "-alert"; "-all" ]
  in
  let mli =
    Option.map
      (fun mli ->
        common @ [ "-stop-after"; "typing"; "-o"; base ^ ".cmi"; mli ])
      cmd.mli
  in
  let ml =
    common
    @ [ "-stop-after"; "lambda" ]
    @ (if cmd.mli <> None then [ "-cmi-file"; base ^ ".cmi" ] else [])
    @ [ "-o"; base ]
    @ (if cmd.impl then [ "-impl" ] else [])
    @ [ cmd.source ]
  in
  ( Option.to_list mli @ [ ml ],
    base ^ ".cmt",
    Option.map (fun _ -> base ^ ".cmti") cmd.mli )

(* The walk of the unit's typed trees: its interface is part of it. *)
let walk cmt cmti =
  match cmti with
  | None -> Walk.read cmt
  | Some cmti -> Walk.union (Walk.read cmt) (Walk.read cmti)

let clean dir =
  Mockdir.remove_tree dir;
  Mockdir.mkdir_p dir

let includes units =
  List.fold_left
    (fun acc u ->
      List.fold_left
        (fun acc d -> if List.mem d acc then acc else acc @ [ d ])
        acc
        (u.cmd.includes @ u.cmd.hidden))
    [] units

let every flag units = List.for_all (fun u -> List.mem flag u.cmd.flags) units

let sees_stdlib () =
  match Load_path.find_normalized "stdlib.cmi" with
  | _ -> true
  | exception Not_found -> false

(* Units are looked up and printed as the commands see them: without the
   standard library directory when every command has [-nostdlib], or the
   compiler's support units, which name [Obj], would be mocked for a unit
   that cannot see them (dune's alias modules); and without opening Stdlib
   when none is on that load path ([Compmisc.initial_env] fails to open
   it). Only then are the mocks read by Deps and compiled without opening
   Stdlib: printed text assumes it open, since Printtyp drops [Stdlib.]
   from a path whose last name is unbound ([Out_type.non_shadowed_stdlib]),
   opened or not. *)
let init_load_path units =
  Mockdir.init_load_path ~nostdlib:(every "-nostdlib" units) (includes units);
  Clflags.nopervasives := not (sees_stdlib ())

(* The unit's directories are visible to some command, or hidden from all
   that see them: a unit only the -H directories of the commands provide. *)
let hidden_file units file =
  let real d = try Unix.realpath d with Unix.Unix_error _ -> d in
  let dir = real (Filename.dirname file) in
  let is d = real (Misc.expand_directory Config.standard_library d) = dir in
  List.exists (fun u -> List.exists is u.cmd.hidden) units
  && not (List.exists (fun u -> List.exists is u.cmd.includes) units)

let find_cmi name =
  match Load_path.find_normalized (Source.file_name name ^ ".cmi") with
  | file -> file
  | exception Not_found ->
      error "cannot find the interface of %s on the command's load path" name

let setup units mode ~interfaces ~work =
  let exe = (List.hd units).cmd.exe in
  (* The standard library directory is never on the load path of a check, or
     a mock removed from the mock directory would be replaced by the real
     interface. By default, the real units of the mode get a directory of
     their own; with [Full], their mocks do. The compiler adds the units of
     the directory of [stdlib.cmi] before opening Stdlib and those of the
     others after, so that they shadow its components (Typemod.initial_env):
     a mock must sit where its real unit was. *)
  let stdlib = Filename.concat work "stdlib" in
  clean stdlib;
  (match mode with
  | Full -> ()
  | Default ->
      let where =
        match Ocamlc.capture ~stderr:false exe [ "-where" ] with
        | 0, out -> String.trim out
        | _ -> error "cannot run %s -where" exe
      in
      List.iter
        (fun name ->
          let file = Source.file_name name ^ ".cmi" in
          let text =
            In_channel.with_open_bin
              (Filename.concat where file)
              In_channel.input_all
          in
          Mockdir.write (Filename.concat stdlib file) text)
        (real_units mode));
  let visible = Filename.concat work "mocks" in
  let hidden_dir = Filename.concat work "hidden" in
  let hidden = Hashtbl.create 16 in
  let real_load_path () = init_load_path units in
  let nopervasives =
    real_load_path ();
    not (sees_stdlib ())
  in
  let place name =
    if mode = Full && Ocamlc.nopervasives name then stdlib
    else
      let hide =
        match Hashtbl.find_opt hidden name with
        | Some h -> h
        | None ->
            real_load_path ();
            let h = hidden_file units (find_cmi name) in
            Hashtbl.replace hidden name h;
            h
      in
      if hide then hidden_dir else visible
  in
  (* Mocks compile as their libraries did, with the hidden ones visible; only
     the unit sees them through -H. *)
  let ocamlc =
    {
      Ocamlc.exe;
      includes = [ stdlib; visible; hidden_dir ];
      opens = [];
      nostdlib = true;
      nopervasives;
    }
  in
  {
    units;
    exe;
    mode;
    stdlib;
    visible;
    hidden_dir;
    out = Filename.concat work "check";
    mockdir = Mockdir.create ocamlc ~place;
    nopervasives;
    env =
      lazy
        ((* Inclusion checks would report the real items' alerts. *)
         Warnings.parse_alert_option "-all";
         ignore (Warnings.parse_options false "-a");
         real_load_path ();
         Compmisc.initial_env ());
    stdlib_map =
      lazy
        (real_load_path ();
         Mockdir.real_maps [] []);
    memo = Hashtbl.create 256;
    uses =
      List.sort_uniq compare
        (List.concat_map (fun u -> u.reference.resolved) units);
    matched = Hashtbl.create 64;
    search = true;
    checks = 0;
    rejected = 0;
    interfaces;
  }

let create ?(interfaces = []) (cmd : Command.t) mode ~work =
  let out = Filename.concat work "reference" in
  clean out;
  let load =
    List.concat_map (fun d -> [ "-I"; d ]) cmd.includes
    @ List.concat_map (fun d -> [ "-H"; d ]) cmd.hidden
  in
  (* As given: the current directory stays on the load path unless the
     command took it off. *)
  let commands, cmt, cmti = unit_commands cmd ~nocwd:cmd.nocwd ~load ~out in
  List.iter
    (fun args ->
      match Ocamlc.capture cmd.exe args with
      | 0, _ -> ()
      | _, output ->
          error "the unit does not compile as given:\n%s" (String.trim output))
    commands;
  setup [ { cmd; reference = walk cmt cmti } ] mode ~interfaces ~work

let library checks ~work =
  match checks with
  | [] -> invalid_arg "Check.library: no unit"
  | first :: _ ->
      let units = List.concat_map (fun t -> t.units) checks in
      let names = List.map (fun u -> u.cmd.name) units in
      List.iter
        (fun u ->
          if
            List.length (List.filter (( = ) u.cmd.name) names) > 1
            || u.cmd.exe <> first.exe
          then
            invalid_arg
              "Check.library: two checks of one unit, or different compilers")
        units;
      let graph =
        List.map
          (fun u ->
            ( u.cmd.name,
              (* An alias does not need its target compiled first: the
                 alias module comes before the units it names. *)
              List.filter
                (fun n ->
                  List.mem n names && not (List.mem n u.reference.aliases))
                u.reference.imports ))
          units
      in
      let order = Deps.sort graph in
      let units =
        List.map (fun n -> List.find (fun u -> u.cmd.name = n) units) order
      in
      setup units first.mode ~interfaces:first.interfaces ~work

let units t = List.map (fun u -> u.cmd.name) t.units
let used t = List.concat_map (fun u -> u.reference.used) t.units
let checks t = t.checks
let rejected t = t.rejected
let real_load_path t = init_load_path t.units
let interface t name = List.assoc_opt name t.interfaces

let by_hand name =
  Printf.sprintf
    "If otterface cannot reproduce the interface of %s, write it by hand and \
     give it with --interface %s=FILE (see otterface --help)."
    name name

(* A unit's mock, from its interface written by hand if there is one. A
   [.cmi] that cannot be printed names its unit, and how to get past it. *)
let load t name =
  let cmi = find_cmi name in
  match Mock.load ?interface:(interface t name) cmi with
  | m -> m
  | exception Printer.Unprintable msg ->
      error "cannot print the interface of %s (%s): %s\n%s" name cmi msg
        (by_hand name)
  | exception Source.Error msg -> error "%s\n%s" msg (by_hand name)

let whole t (m : Mock.t) =
  real_load_path t;
  Mock.load ?interface:m.supplied m.cmi

let merge t mocks =
  real_load_path t;
  let own = units t in
  let names =
    List.sort_uniq compare (List.map (fun (m : Mock.t) -> m.name) mocks)
  in
  List.filter_map
    (fun n ->
      if List.mem n own then None
      else
        match List.filter (fun (m : Mock.t) -> m.name = n) mocks with
        | [] -> None
        | m :: ms ->
            List.iter
              (fun (m' : Mock.t) ->
                if Digest.file m'.cmi <> Digest.file m.cmi then
                  error "the commands see two interfaces of %s: %s and %s" n
                    m.cmi m'.cmi)
              ms;
            Some (List.fold_left Mock.merge m ms))
    names

let sources mocks = List.map Mock.source mocks

(* The real Stdlib as an alias map for Deps: constant, since Stdlib is
   never mocked by default. *)
let maps t = match t.mode with Default -> Lazy.force t.stdlib_map | Full -> []

let stdlib_aliases t =
  List.concat_map
    (fun (name, sg) ->
      if name = "Stdlib" then List.filter_map Names.alias sg else [])
    (maps t)

(* Units that translation, not typing, loads: a lazy pattern, an object, a
   recursive module. *)
let support = [ "CamlinternalLazy"; "CamlinternalOO"; "CamlinternalMod" ]

(* [mocks] and the units they mention, until none is missing, except the real
   units of the mode and the units checked. *)
let rec close t ~outline mocks =
  let missing =
    Deps.externals ~nopervasives:t.nopervasives ~maps:(maps t) (sources mocks)
    |> List.filter (fun n ->
        (not (List.mem n (real_units t.mode))) && not (List.mem n (units t)))
  in
  (* A mock names Stdlib's units as if Stdlib were open: Printtyp writes
     [Stdlib__Obj.t] as [Obj.t] whenever [Stdlib.Obj] can be found. With
     Stdlib mocked, only its mock resolves them, so until it is among the
     mocks, another missing name may be one of Stdlib's. *)
  let missing = if List.mem "Stdlib" missing then [ "Stdlib" ] else missing in
  if missing = [] then mocks
  else
    close t ~outline
      (mocks
      @ List.map
          (fun n ->
            let m = load t n in
            if outline n then Mock.outline m else m)
          missing)

let complete t ~outline mocks =
  real_load_path t;
  close t ~outline mocks

let mocks t ~seed ~outline =
  real_load_path t;
  let real = real_units t.mode in
  let r =
    match t.units with
    | [ u ] -> u.reference
    | _ -> invalid_arg "Check.mocks: a library"
  in
  let load n = load t n in
  let available n =
    match Load_path.find_normalized (Source.file_name n ^ ".cmi") with
    | _ -> true
    | exception Not_found -> false
  in
  let loaded =
    (* An import without a CRC was never read ([-no-alias-deps]): nothing in
       it can matter to the unit, and its own command may not even see it.
       Nor was an import whose interface is not on the load path: the
       compiler records the imports of every interface it reads as the
       unit's, with their CRCs, without reading them (Persistent_env). *)
    List.filter
      (fun n ->
        (not (List.mem n real)) && (not (List.mem n r.aliases)) && available n)
      r.imports
    @ List.filter
        (fun n ->
          (not (List.mem n real)) && (not (List.mem n r.imports)) && available n)
        support
    |> List.map load
  in
  let exceptions =
    List.filter_map (fun (ty, c) -> if ty = "exn" then Some c else None) r.used
  in
  let seeded types =
    List.map
      (fun (m : Mock.t) ->
        if
          (* The compiler's support units ([CamlinternalLazy],
             [CamlinternalOO], ...) hold values it looks up by name. *)
          seed m.name
          && (not (List.mem m.name r.module_uses))
          && not (String.starts_with ~prefix:"Camlinternal" m.name)
        then Mock.seed ~values:r.values ~exceptions ~types m
        else m)
      loaded
  in
  (* The types kept are those named by the unit or by what is kept, until
     nothing more is named. *)
  let rec fix types =
    let mocks = seeded types in
    let types' =
      List.sort_uniq compare (types @ List.concat_map Mock.type_names mocks)
    in
    if types' = types then mocks else fix types'
  in
  close t ~outline (fix r.types)

(* Stdlib and CamlinternalFormatBasics first: every other mock opens Stdlib
   (unless the commands see none), which Deps does not count as a
   dependency. *)
let sorted t mocks =
  let graph =
    Deps.graph ~nopervasives:t.nopervasives ~maps:(maps t) (sources mocks)
  in
  let names = Deps.sort graph in
  let first = [ "CamlinternalFormatBasics"; "Stdlib" ] in
  let names =
    List.filter (fun n -> List.mem n names) first
    @ List.filter (fun n -> not (List.mem n first)) names
  in
  ( List.map (fun n -> List.find (fun (m : Mock.t) -> m.name = n) mocks) names,
    graph )

let order t mocks = fst (sorted t mocks)

let texts t mocks =
  let mocks, graph = sorted t mocks in
  List.map
    (fun (m : Mock.t) -> (m.name, Mock.text m, List.assoc m.name graph))
    mocks

type outcome =
  | Passes
  | Mock_fails of string * string
  | Unit_fails of string * string list

(* The units that the paths of [facts] start from ([v:F.f : ...] from [F],
   [c:A/Lib.t] from [Lib]), among [mocks]: the fingerprint reads
   [Stdlib__X] as [X] (Walk.normalize). *)
let involved mocks facts =
  let head fact =
    match String.index_opt fact ':' with
    | None -> None
    | Some i ->
        let rest = String.sub fact (i + 1) (String.length fact - i - 1) in
        let path =
          match (String.sub fact 0 i, String.index_opt rest '/') with
          | ("c" | "l"), Some j ->
              String.sub rest (j + 1) (String.length rest - j - 1)
          | _ -> rest
        in
        let stop =
          List.fold_left
            (fun stop c ->
              match String.index_opt path c with
              | Some k -> min stop k
              | None -> stop)
            (String.length path) [ '.'; '('; ' ' ]
        in
        Some (String.sub path 0 stop)
  in
  let heads = List.filter_map head facts in
  List.filter_map
    (fun (m : Mock.t) ->
      if List.exists (fun h -> h = m.name || "Stdlib__" ^ h = m.name) heads then
        Some m.name
      else None)
    mocks

let debug = Sys.getenv_opt "OTTERFACE_DEBUG" <> None
let verify = Sys.getenv_opt "OTTERFACE_VERIFY_UNBOUND" <> None

(* A name the candidate leaves unbound, as the mocks are compiled: the real
   units of the mode beside them, Stdlib opened unless the commands see
   none. *)
let unbound t mocks =
  Unbound.find
    {
      mocks = List.map (fun (m : Mock.t) -> (m.name, m.signature)) mocks;
      real =
        List.map (fun n -> (n, List.assoc_opt n (maps t))) (real_units t.mode);
      opaque_units = units t;
      stdlib = not t.nopervasives;
    }
    ~uses:t.uses

(* The real interface of [m] matches its compiled mock: the mock demands
   nothing more. Removing a declaration can make a name elsewhere in the
   mocks resolve to another type of the same name (a predefined one, or one
   of Stdlib), which still compiles: this check refuses it. *)
let matches t (m : Mock.t) =
  let mock = (Cmi_format.read_cmi (Mockdir.cmi t.mockdir m.name)).cmi_sign in
  match Includemod.signatures (Lazy.force t.env) ~mark:false m.real mock with
  | _ -> Ok ()
  | exception exn ->
      Error
        (match Location.error_of_exn exn with
        | Some (`Ok report) -> Format.asprintf "%a" Location.print_report report
        | _ -> Printexc.to_string exn)

let run t mocks texts =
  let why outcome msg =
    if debug then prerr_endline ("otterface: check failed: " ^ msg);
    outcome
  in
  if debug then
    prerr_endline
      ("otterface: check:\n"
      ^ String.concat "" (List.map (fun (n, x, _) -> n ^ ":\n" ^ x) texts));
  match Mockdir.compile ~quiet:(not debug) t.mockdir texts with
  | exception Mockdir.Failed (name, msg) -> why (Mock_fails (name, msg)) msg
  | _ -> (
      (* A mock compiled when it was last matched is as it was then, and so
         is the verdict: a mock whose match failed fails again when the next
         check leaves it as it was. Not only the mocks this check recompiled:
         a call that failed may have recompiled some before failing. *)
      let matched (m : Mock.t) =
        let now = Mockdir.compilation t.mockdir m.name in
        match Hashtbl.find_opt t.matched m.name with
        | Some (c, r) when Some c = now -> r
        | _ ->
            let r = matches t m in
            Option.iter (fun c -> Hashtbl.replace t.matched m.name (c, r)) now;
            r
      in
      match
        List.find_map
          (fun (m : Mock.t) ->
            match matched m with
            | Ok () -> None
            | Error msg -> Some (m.name, msg))
          mocks
      with
      | Some (name, msg) ->
          let msg =
            Printf.sprintf "the real %s does not match its mock: %s" name msg
          in
          why (Mock_fails (name, msg)) msg
      | None -> (
          let out = t.out in
          clean out;
          let library = List.length t.units > 1 in
          let load =
            [ "-nostdlib"; "-I"; t.stdlib; "-I"; t.visible; "-H"; t.hidden_dir ]
            @ if library then [ "-I"; out ] else []
          in
          let the u =
            if library then "the unit " ^ u.cmd.name else "the unit"
          in
          (* Each unit in build order, against the mocks and the units
             before it. *)
          let unit_outcome u =
            let commands, cmt, cmti =
              unit_commands u.cmd ~nocwd:true ~load ~out
            in
            let failed =
              List.find_map
                (fun args ->
                  match Ocamlc.capture t.exe args with
                  | 0, _ -> None
                  | _, output -> Some output)
                commands
            in
            match failed with
            | Some output ->
                Some
                  (why
                     (Unit_fails (String.trim output, []))
                     (the u ^ " does not compile:\n" ^ String.trim output))
            | None ->
                let found = (walk cmt cmti).fingerprint in
                let expected = u.reference.fingerprint in
                if found = expected then None
                else
                  let minus a b = List.filter (fun x -> not (List.mem x b)) a in
                  let lost = minus expected found
                  and gained = minus found expected in
                  let msg =
                    String.concat "\n"
                      (((if library then u.cmd.name ^ ": " else "")
                       ^ "names resolve differently:")
                       :: List.map (( ^ ) "- ") lost
                      @ List.map (( ^ ) "+ ") gained)
                  in
                  Some
                    (why (Unit_fails (msg, involved mocks (lost @ gained))) msg)
          in
          match List.find_map unit_outcome t.units with
          | Some outcome -> outcome
          | None -> Passes))

let wrongly_rejected name =
  error
    "a candidate passed the check that the search for unbound names rejected \
     (%s): this is a bug of otterface, please report it"
    name

let diagnose ?(log = ignore) t mocks =
  t.checks <- t.checks + 1;
  let outcome = run t mocks (texts t mocks) in
  (* Mocks that pass leave no name unbound. If the search finds one, it is
     wrong about something these mocks hold, and would reject every candidate
     that keeps it: pruning would stop there, with no error. *)
  (if outcome = Passes && t.search then
     match unbound t mocks with
     | None -> ()
     | Some name when verify -> wrongly_rejected name
     | Some name ->
         t.search <- false;
         log
           (Printf.sprintf
              "the search for unbound names rejects mocks that pass (%s): \
               every candidate is compiled instead; this is a bug of \
               otterface, please report it"
              name));
  outcome

let check t mocks =
  let texts = texts t mocks in
  (* A digest, not the text: a unit of a large library runs thousands of
     checks over hundreds of mocks, and a library keeps every unit's memo
     until its merge is pruned. *)
  let key =
    Digest.string
      (String.concat "\000" (List.map (fun (n, x, _) -> n ^ "\001" ^ x) texts))
  in
  match Hashtbl.find_opt t.memo key with
  | Some ok -> ok
  | None ->
      t.checks <- t.checks + 1;
      (* A candidate that leaves a name unbound fails without compiling;
         with OTTERFACE_VERIFY_UNBOUND, it is compiled anyway, and must
         fail. *)
      let unbound = if t.search then unbound t mocks else None in
      Option.iter
        (fun name ->
          t.rejected <- t.rejected + 1;
          if debug then prerr_endline ("otterface: check rejected: " ^ name))
        unbound;
      let ok =
        match unbound with
        | Some _ when not verify -> false
        | _ -> (
            let ok = run t mocks texts = Passes in
            match unbound with
            | Some name when ok -> wrongly_rejected name
            | _ -> ok)
      in
      Hashtbl.add t.memo key ok;
      ok

let contract t mocks =
  let texts = texts t mocks in
  (match Mockdir.compile t.mockdir texts with
  | _ -> ()
  | exception Mockdir.Failed (name, msg) ->
      error "the final mock of %s does not compile: %s" name msg);
  List.iter
    (fun (m : Mock.t) ->
      match matches t m with
      | Ok () -> ()
      | Error why ->
          error "the real %s does not match its pruned mock: %s" m.name why)
    mocks
