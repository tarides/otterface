open Otterface_sig

type mode = Default | Full

type t = {
  cmd : Command.t;
  mode : mode;
  work : string;
  real : string list;
  mockdir : Mockdir.t;
  reference : Walk.t;
  env : Env.t Lazy.t;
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
let unit_commands (cmd : Command.t) ~load ~out =
  let base = Filename.concat out (Source.file_name cmd.name) in
  let common =
    [ "-c" ] @ cmd.flags @ load
    @ List.concat_map (fun m -> [ "-open"; m ]) cmd.opens
    @ [ "-bin-annot"; "-nocwd"; "-w"; "-a"; "-alert"; "-all" ]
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
  (Option.to_list mli @ [ ml ], base ^ ".cmt")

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
  let commands, cmt = unit_commands cmd ~load ~out in
  List.iter
    (fun args ->
      match Ocamlc.capture cmd.exe args with
      | 0, _ -> ()
      | _, output ->
          error "the unit does not compile as given:\n%s" (String.trim output))
    commands;
  (* The real units of the mode, alone in a directory: the standard library
     directory is never on the load path of a check, or a mock removed from
     the mock directory would be replaced by the real interface. *)
  let real =
    match mode with
    | Full -> []
    | Default ->
        let dir = Filename.concat work "real" in
        clean dir;
        let stdlib =
          match Ocamlc.capture cmd.exe [ "-where" ] with
          | 0, out -> String.trim out
          | _ -> error "cannot run %s -where" cmd.exe
        in
        List.iter
          (fun name ->
            let file = Source.file_name name ^ ".cmi" in
            let text =
              In_channel.with_open_bin
                (Filename.concat stdlib file)
                In_channel.input_all
            in
            Mockdir.write (Filename.concat dir file) text)
          (real_units mode);
        [ dir ]
  in
  let ocamlc =
    { Ocamlc.exe = cmd.exe; includes = real; opens = []; nostdlib = true }
  in
  {
    cmd;
    mode;
    work;
    real;
    mockdir = Mockdir.create ocamlc ~dir:(Filename.concat work "mocks");
    reference = Walk.read cmt;
    env =
      lazy
        ((* Inclusion checks would report the real items' alerts. *)
         Warnings.parse_alert_option "-all";
         ignore (Warnings.parse_options false "-a");
         Mockdir.init_load_path (cmd.includes @ cmd.hidden);
         Compmisc.initial_env ());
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

let maps t mocks =
  match t.mode with
  | Default -> Mockdir.real_maps [] (sources mocks)
  | Full -> []

let mocks t ~seed ~outline =
  real_load_path t;
  let real = real_units t.mode in
  let r = t.reference in
  let loaded =
    List.filter (fun n -> not (List.mem n real)) r.imports
    |> List.map (fun n -> Mock.load (find_cmi n))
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
      Deps.externals ~maps:(maps t mocks) (sources mocks)
      |> List.filter (fun n -> not (List.mem n real))
    in
    if missing = [] then mocks
    else
      close
        (mocks
        @ List.map
            (fun n ->
              let m = Mock.load (find_cmi n) in
              if outline n then Mock.outline m else m)
            missing)
  in
  close (fix r.types)

let order t mocks =
  let names = Deps.order ~maps:(maps t mocks) (sources mocks) in
  let first = [ "CamlinternalFormatBasics"; "Stdlib" ] in
  let names =
    List.filter (fun n -> List.mem n names) first
    @ List.filter (fun n -> not (List.mem n first)) names
  in
  List.map (fun n -> List.find (fun (m : Mock.t) -> m.name = n) mocks) names

let texts t mocks =
  let graph = Deps.graph ~maps:(maps t mocks) (sources mocks) in
  List.map
    (fun (m : Mock.t) ->
      (m.name, Mockdir.text (Mock.source m), List.assoc m.name graph))
    (order t mocks)

type outcome = Passes | Mock_fails of string | Unit_fails

let debug = Sys.getenv_opt "OTTERFACE_DEBUG" <> None

(* The real interface of [m] matches its compiled mock: the mock demands
   nothing more. Removing a declaration can make a name elsewhere in the
   mocks resolve to another type of the same name (a predefined one, or one
   of Stdlib), which still compiles: this check refuses it. *)
let matches t (m : Mock.t) =
  let file =
    Filename.concat (Mockdir.dir t.mockdir) (Source.file_name m.name ^ ".cmi")
  in
  let mock = (Cmi_format.read_cmi file).cmi_sign in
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
  | exception Mockdir.Failed (name, msg) -> why (Mock_fails name) msg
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
          why (Mock_fails name)
            (Printf.sprintf "the real %s does not match its mock: %s" name msg)
      | None ->
          let out = Filename.concat t.work "check" in
          clean out;
          let load =
            "-nostdlib"
            :: List.concat_map
                 (fun d -> [ "-I"; d ])
                 (Mockdir.dir t.mockdir :: t.real)
          in
          let commands, cmt = unit_commands t.cmd ~load ~out in
          if
            not
              (List.for_all
                 (fun args -> Ocamlc.run ~quiet:(not debug) t.cmd.exe args = 0)
                 commands
              && Sys.file_exists cmt)
          then why Unit_fails "the unit does not compile"
          else
            let found = (Walk.read cmt).fingerprint in
            let expected = t.reference.fingerprint in
            if found = expected then Passes
            else
              let minus a b = List.filter (fun x -> not (List.mem x b)) a in
              why Unit_fails
                (String.concat "\n"
                   ("names resolve differently:"
                    :: List.map (( ^ ) "- ") (minus expected found)
                   @ List.map (( ^ ) "+ ") (minus found expected))))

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
