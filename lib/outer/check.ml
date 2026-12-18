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
  one_unit : bool;
      (** The mocks but those that must stay units of their own are members of
          {!Mock_unit.name}. *)
  where : string;  (** The standard library directory, resolved. *)
  hidden : string -> bool;  (** The units only [-H] provides. *)
  members : (string, string * string list) Hashtbl.t;
      (** The members of {!Mock_unit.name} when it was last compiled, with their
          text and the members they depend on. *)
  work : string;
  env : Env.t Lazy.t;
  stdlib_map : (string * Parsetree.signature) list Lazy.t;
  memo : (string, bool) Hashtbl.t;
  mutable checks : int;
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
let unit_commands ?(opens = []) (cmd : Command.t) ~nocwd ~load ~out =
  let base = Filename.concat out (Source.file_name cmd.name) in
  let common =
    [ "-c" ] @ cmd.flags @ load
    @ List.concat_map (fun m -> [ "-open"; m ]) (opens @ cmd.opens)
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

let real_dir d = try Unix.realpath d with Unix.Unix_error _ -> d

let setup units mode ~one_unit ~work =
  let exe = (List.hd units).cmd.exe in
  if one_unit then
    List.iter
      (fun u ->
        if
          u.cmd.name = Mock_unit.name
          || List.mem Mock_unit.name u.reference.imports
        then
          error "--one-mock-unit: the unit %s is named %s or imports it"
            u.cmd.name Mock_unit.name)
      units;
  let where =
    match Ocamlc.capture exe [ "-where" ] with
    | 0, out -> String.trim out
    | _ -> error "cannot run %s -where" exe
  in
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
  let real_load_path () = Mockdir.init_load_path (includes units) in
  let is_hidden name =
    match Hashtbl.find_opt hidden name with
    | Some h -> h
    | None ->
        real_load_path ();
        let h = hidden_file units (find_cmi name) in
        Hashtbl.replace hidden name h;
        h
  in
  let place name =
    if name = Mock_unit.name then visible
    else if mode = Full && Ocamlc.nopervasives name then stdlib
    else if is_hidden name then hidden_dir
    else visible
  in
  (* Mocks compile as their libraries did, with the hidden ones visible; only
     the unit sees them through -H. *)
  let ocamlc =
    {
      Ocamlc.exe;
      includes = [ stdlib; visible; hidden_dir ];
      opens = [];
      nostdlib = true;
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
    one_unit;
    where = real_dir where;
    hidden = is_hidden;
    members = Hashtbl.create 64;
    work;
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
    checks = 0;
  }

let create ?(one_unit = false) (cmd : Command.t) mode ~work =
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
  setup [ { cmd; reference = walk cmt cmti } ] mode ~one_unit ~work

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
      setup units first.mode ~one_unit:first.one_unit ~work

let units t = List.map (fun u -> u.cmd.name) t.units
let used t = List.concat_map (fun u -> u.reference.used) t.units
let checks t = t.checks
let real_load_path t = Mockdir.init_load_path (includes t.units)

let whole t (m : Mock.t) =
  real_load_path t;
  Mock.load m.cmi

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
    Deps.externals ~maps:(maps t) (sources mocks)
    |> List.filter (fun n ->
        (not (List.mem n (real_units t.mode))) && not (List.mem n (units t)))
  in
  if missing = [] then mocks
  else
    close t ~outline
      (mocks
      @ List.map
          (fun n ->
            let m = Mock.load (find_cmi n) in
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
  let load n = Mock.load (find_cmi n) in
  let available n =
    match Load_path.find_normalized (Source.file_name n ^ ".cmi") with
    | _ -> true
    | exception Not_found -> false
  in
  let loaded =
    (* An import without a CRC was never read ([-no-alias-deps]): nothing in
       it can matter to the unit, and its own command may not even see it. *)
    List.filter
      (fun n -> (not (List.mem n real)) && not (List.mem n r.aliases))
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

(* Stdlib and CamlinternalFormatBasics first: every other mock opens Stdlib,
   which Deps does not count as a dependency. *)
let sorted t mocks =
  let graph = Deps.graph ~maps:(maps t) (sources mocks) in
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
  | Unit_fails of string
  | Cycle of string list

(* With [--one-mock-unit], the mocks that stay units of their own: those of
   the standard library, which the compiler finds by unit name (the aliases
   of Stdlib, the Camlinternal* units translation looks up); those only -H
   provides, which the unit must not see by name; and every mock these
   mention, aliases included. *)
let split t mocks =
  let graph = Deps.graph ~aliases:true ~maps:(maps t) (sources mocks) in
  let own (m : Mock.t) =
    Ocamlc.nopervasives m.name
    || real_dir (Filename.dirname m.cmi) = t.where
    || t.hidden m.name
  in
  let rec grow files =
    let files' =
      List.sort_uniq compare
        (files @ List.concat_map (fun n -> List.assoc n graph) files)
    in
    if files' = files then files else grow files'
  in
  let files =
    grow
      (List.sort_uniq compare
         (List.filter_map
            (fun (m : Mock.t) -> if own m then Some m.name else None)
            mocks))
  in
  List.partition (fun (m : Mock.t) -> List.mem m.name files) mocks

(* What a check compiles: the mocks as {!Mockdir.compile} takes them, and,
   with [--one-mock-unit], the members of the one unit in its order, as
   {!Mockdir.outdated} takes them (their text, and every mock they depend on),
   and the member at each line of its text. *)
type plan = {
  compile : (string * string * string list) list;
  members : (string * string * string list) list;
  member_at : int -> string option;
}

(* [all] are the texts of [mocks]. *)
let plan t mocks all =
  if not t.one_unit then
    Ok { compile = all; members = []; member_at = (fun _ -> None) }
  else
    let files, members = split t mocks in
    let rewritten =
      Mock_unit.rewrite
        (List.map (fun (m : Mock.t) -> (m.name, m.signature)) members)
    in
    let member_names = List.map fst rewritten in
    let file_names = List.map (fun (m : Mock.t) -> m.name) files in
    let graph =
      Deps.graph ~aliases:true ~maps:(maps t)
        (sources files
        @ List.map2
            (fun m (_, signature) -> { (Mock.source m) with signature })
            members rewritten)
    in
    let among names n =
      List.filter (fun d -> List.mem d names) (List.assoc n graph)
    in
    match
      Deps.sort (List.map (fun n -> (n, among member_names n)) member_names)
    with
    | exception Deps.Cycle cycle -> Error (Cycle cycle)
    | order ->
        let sorted = List.map (fun n -> (n, List.assoc n rewritten)) order in
        let text, member_at = Mock_unit.text sorted in
        (* The unit opens Stdlib (a mock with --mock-stdlib), even with no
           member that would depend on it. *)
        let file_deps =
          List.sort_uniq compare
            (List.filter (fun n -> List.mem n file_names) [ "Stdlib" ]
            @ List.concat_map (among file_names) member_names)
        in
        Ok
          {
            compile = texts t files @ [ (Mock_unit.name, text, file_deps) ];
            members =
              List.map
                (fun (n, sg) ->
                  ( n,
                    Format.asprintf "%a@." Pprintast.signature sg,
                    among (member_names @ file_names) n ))
                sorted;
            member_at;
          }

let debug = Sys.getenv_opt "OTTERFACE_DEBUG" <> None

(* The compiled signature of each mock, read once. *)
let compiled t plan =
  let one = lazy (Cmi_format.read_cmi (Mockdir.cmi t.mockdir Mock_unit.name)) in
  fun (m : Mock.t) ->
    if List.exists (fun (n, _, _) -> n = m.name) plan.members then
      Mock_unit.member (Lazy.force one).cmi_sign m.name
    else (Cmi_format.read_cmi (Mockdir.cmi t.mockdir m.name)).cmi_sign

(* The real interface of [m] matches its compiled mock: the mock demands
   nothing more. Removing a declaration can make a name elsewhere in the
   mocks resolve to another type of the same name (a predefined one, or one
   of Stdlib), which still compiles: this check refuses it. *)
let matches t compiled (m : Mock.t) =
  match
    Includemod.signatures (Lazy.force t.env) ~mark:false m.real (compiled m)
  with
  | _ -> Ok ()
  | exception exn ->
      Error
        (match Location.error_of_exn exn with
        | Some (`Ok report) -> Format.asprintf "%a" Location.print_report report
        | _ -> Printexc.to_string exn)

(* The member of the one unit that the compiler's message [msg] blames: the
   line of its first error in the unit. *)
let blamed plan msg =
  let file = Source.file_name Mock_unit.name ^ ".mli\", line " in
  let n = String.length file in
  let rec find i =
    if i + n > String.length msg then None
    else if String.sub msg i n = file then Some i
    else find (i + 1)
  in
  match find 0 with
  | None -> None
  | Some i ->
      let j = i + String.length file in
      let k = ref j in
      while !k < String.length msg && msg.[!k] >= '0' && msg.[!k] <= '9' do
        incr k
      done;
      Option.bind (int_of_string_opt (String.sub msg j (!k - j))) plan.member_at

(* Compiles the mocks of [plan]; the mocks recompiled, members included. *)
let compile_plan ?quiet t plan =
  match Mockdir.compile ?quiet t.mockdir plan.compile with
  | exception (Mockdir.Failed (name, msg) as exn) ->
      Hashtbl.reset t.members;
      if name = Mock_unit.name then
        match blamed plan msg with
        | Some member -> raise (Mockdir.Failed (member, msg))
        | None -> raise exn
      else raise exn
  | recompiled ->
      if not t.one_unit then recompiled
      else
        let files = List.filter (( <> ) Mock_unit.name) recompiled in
        let members = Mockdir.outdated ~changed:files t.members plan.members in
        Hashtbl.reset t.members;
        List.iter
          (fun (n, text, deps) -> Hashtbl.replace t.members n (text, deps))
          plan.members;
        files @ members

let run t mocks plan =
  let why outcome msg =
    if debug then prerr_endline ("otterface: check failed: " ^ msg);
    outcome
  in
  if debug then
    prerr_endline
      ("otterface: check:\n"
      ^ String.concat ""
          (List.map (fun (n, x, _) -> n ^ ":\n" ^ x) plan.compile));
  match compile_plan ~quiet:(not debug) t plan with
  | exception Mockdir.Failed (name, msg) -> why (Mock_fails (name, msg)) msg
  | recompiled -> (
      let compiled = compiled t plan in
      match
        List.find_map
          (fun (m : Mock.t) ->
            if List.mem m.name recompiled then
              match matches t compiled m with
              | Ok () -> None
              | Error msg -> Some (m.name, msg)
            else None)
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
          let opens = if t.one_unit then [ Mock_unit.name ] else [] in
          let the u =
            if library then "the unit " ^ u.cmd.name else "the unit"
          in
          (* Each unit in build order, against the mocks and the units
             before it. *)
          let unit_outcome u =
            let commands, cmt, cmti =
              unit_commands ~opens u.cmd ~nocwd:true ~load ~out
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
                     (Unit_fails (String.trim output))
                     (the u ^ " does not compile:\n" ^ String.trim output))
            | None ->
                let found = (walk cmt cmti).fingerprint in
                let found =
                  if t.one_unit then Walk.unqualify Mock_unit.name found
                  else found
                in
                let expected = u.reference.fingerprint in
                if found = expected then None
                else
                  let minus a b = List.filter (fun x -> not (List.mem x b)) a in
                  let msg =
                    String.concat "\n"
                      (((if library then u.cmd.name ^ ": " else "")
                       ^ "names resolve differently:")
                       :: List.map (( ^ ) "- ") (minus expected found)
                      @ List.map (( ^ ) "+ ") (minus found expected))
                  in
                  Some (why (Unit_fails msg) msg)
          in
          match List.find_map unit_outcome t.units with
          | Some outcome -> outcome
          | None -> Passes))

let diagnose t mocks =
  t.checks <- t.checks + 1;
  match plan t mocks (texts t mocks) with
  | Error outcome -> outcome
  | Ok plan -> run t mocks plan

let check t mocks =
  let texts = texts t mocks in
  let key =
    String.concat "\000" (List.map (fun (n, x, _) -> n ^ "\001" ^ x) texts)
  in
  match Hashtbl.find_opt t.memo key with
  | Some ok -> ok
  | None ->
      t.checks <- t.checks + 1;
      let ok =
        match plan t mocks texts with
        | Error _ -> false
        | Ok plan -> run t mocks plan = Passes
      in
      Hashtbl.add t.memo key ok;
      ok

let contract_files t mocks =
  let texts = texts t mocks in
  (match Mockdir.compile t.mockdir texts with
  | _ -> ()
  | exception Mockdir.Failed (name, msg) ->
      error "the final mock of %s does not compile: %s" name msg);
  let compiled m =
    (Cmi_format.read_cmi (Mockdir.cmi t.mockdir m.Mock.name)).cmi_sign
  in
  List.iter
    (fun (m : Mock.t) ->
      match matches t compiled m with
      | Ok () -> ()
      | Error why ->
          error "the real %s does not match its pruned mock: %s" m.name why)
    mocks

let contract t mocks =
  if not t.one_unit then contract_files t mocks
  else begin
    (* The outerface is printed as separate mocks, which is how mockerface
       compiles it: they are checked as such. *)
    let files =
      setup t.units t.mode ~one_unit:false
        ~work:(Filename.concat t.work "files")
    in
    contract_files files mocks;
    match diagnose files mocks with
    | Passes -> ()
    | Mock_fails (_, why) | Unit_fails why ->
        error
          "the mocks pass the check as members of one unit, not as separate \
           units (please report it):\n\
           %s"
          why
    | Cycle _ -> assert false (* only with [one_unit] *)
  end
