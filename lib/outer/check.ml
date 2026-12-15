open Otterface_sig

type mode = Default | Full

type t = {
  cmd : Command.t;
  mode : mode;
  work : string;
  stdlib : string;
      (** The directory of [stdlib.cmi]: the real one and
          [camlinternalFormatBasics.cmi] by default, their mocks with [Full]. *)
  visible : string;  (** The other mocks. *)
  hidden_dir : string;  (** The mocks of the units only [-H] provides. *)
  hidden : (string, unit) Hashtbl.t;  (** Those units. *)
  mockdir : Mockdir.t;
  reference : Walk.t;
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

let create (cmd : Command.t) mode ~work =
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
        match Ocamlc.capture cmd.exe [ "-where" ] with
        | 0, out -> String.trim out
        | _ -> error "cannot run %s -where" cmd.exe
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
  let place name =
    if mode = Full && Ocamlc.nopervasives name then stdlib
    else if Hashtbl.mem hidden name then hidden_dir
    else visible
  in
  (* Mocks compile as their libraries did, with the hidden ones visible; only
     the unit sees them through -H. *)
  let ocamlc =
    {
      Ocamlc.exe = cmd.exe;
      includes = [ stdlib; visible; hidden_dir ];
      opens = [];
      nostdlib = true;
    }
  in
  let real_load_path () = Mockdir.init_load_path (cmd.includes @ cmd.hidden) in
  {
    cmd;
    mode;
    work;
    stdlib;
    visible;
    hidden_dir;
    hidden;
    mockdir = Mockdir.create ocamlc ~place;
    reference = walk cmt cmti;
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

let reference t = t.reference
let checks t = t.checks
let real_load_path t = Mockdir.init_load_path (t.cmd.includes @ t.cmd.hidden)

let find_cmi name =
  match Load_path.find_normalized (Source.file_name name ^ ".cmi") with
  | file -> file
  | exception Not_found ->
      error "cannot find the interface of %s on the command's load path" name

let sources mocks = List.map Mock.source mocks

(* The real Stdlib as an alias map for Deps: constant, since Stdlib is
   never mocked by default. *)
let maps t = match t.mode with Default -> Lazy.force t.stdlib_map | Full -> []

(* A unit only the command's -H directories provide. *)
let is_hidden t file =
  let real d = try Unix.realpath d with Unix.Unix_error _ -> d in
  let dir = real (Filename.dirname file) in
  List.exists
    (fun d -> real (Misc.expand_directory Config.standard_library d) = dir)
    t.cmd.hidden
  && not
       (List.exists
          (fun d ->
            real (Misc.expand_directory Config.standard_library d) = dir)
          t.cmd.includes)

(* Units that translation, not typing, loads: a lazy pattern, an object, a
   recursive module. *)
let support = [ "CamlinternalLazy"; "CamlinternalOO"; "CamlinternalMod" ]

let mocks t ~seed ~outline =
  real_load_path t;
  let real = real_units t.mode in
  let r = t.reference in
  let load n =
    let file = find_cmi n in
    if is_hidden t file then Hashtbl.replace t.hidden n ();
    Mock.load file
  in
  let available n =
    match Load_path.find_normalized (Source.file_name n ^ ".cmi") with
    | _ -> true
    | exception Not_found -> false
  in
  let loaded =
    List.filter (fun n -> not (List.mem n real)) r.imports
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
        (* The compiler's support units ([CamlinternalLazy],
           [CamlinternalOO], ...) hold values it looks up by name. *)
        if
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
  let rec close mocks =
    let missing =
      Deps.externals ~maps:(maps t) (sources mocks)
      |> List.filter (fun n -> not (List.mem n real))
    in
    if missing = [] then mocks
    else
      close
        (mocks
        @ List.map
            (fun n ->
              let m = load n in
              if outline n then Mock.outline m else m)
            missing)
  in
  close (fix r.types)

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

type outcome = Passes | Mock_fails of string * string | Unit_fails of string

let debug = Sys.getenv_opt "OTTERFACE_DEBUG" <> None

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
  | recompiled -> (
      match
        List.find_map
          (fun (m : Mock.t) ->
            if List.mem m.name recompiled then
              match matches t m with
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
          let out = Filename.concat t.work "check" in
          clean out;
          let load =
            [ "-nostdlib"; "-I"; t.stdlib; "-I"; t.visible; "-H"; t.hidden_dir ]
          in
          let commands, cmt, cmti =
            unit_commands t.cmd ~nocwd:true ~load ~out
          in
          let failed =
            List.find_map
              (fun args ->
                match Ocamlc.capture t.cmd.exe args with
                | 0, _ -> None
                | _, output -> Some output)
              commands
          in
          match failed with
          | Some output ->
              why
                (Unit_fails (String.trim output))
                ("the unit does not compile:\n" ^ String.trim output)
          | None ->
              let found = (walk cmt cmti).fingerprint in
              let expected = t.reference.fingerprint in
              if found = expected then Passes
              else
                let minus a b = List.filter (fun x -> not (List.mem x b)) a in
                let msg =
                  String.concat "\n"
                    ("names resolve differently:"
                     :: List.map (( ^ ) "- ") (minus expected found)
                    @ List.map (( ^ ) "+ ") (minus found expected))
                in
                why (Unit_fails msg) msg))

let diagnose t mocks =
  t.checks <- t.checks + 1;
  run t mocks (texts t mocks)

let check t mocks =
  let texts = texts t mocks in
  let key =
    String.concat "\000" (List.map (fun (n, x, _) -> n ^ "\001" ^ x) texts)
  in
  match Hashtbl.find_opt t.memo key with
  | Some ok -> ok
  | None ->
      t.checks <- t.checks + 1;
      let ok = run t mocks texts = Passes in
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
