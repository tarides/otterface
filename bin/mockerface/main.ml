open Otterface_sig
open Mockdir

(* The files of the previous run in [out], listed in [manifest], are removed
   first, so that a mock left over from an earlier input does not make a unit
   compile against a module it no longer has. *)
let manifest = ".mockerface"

let canonical file =
  Filename.concat
    (Unix.realpath (Filename.dirname file))
    (Filename.basename file)

let previous_outputs ~out =
  let listed = Filename.concat out manifest in
  if Sys.file_exists listed then
    In_channel.with_open_text listed In_channel.input_lines
    |> List.filter (fun name -> name <> "" && Filename.basename name = name)
  else []

let replace_outputs ~out ~inputs files =
  let inputs = List.map canonical inputs in
  let is_input file = List.mem (canonical file) inputs in
  List.iter
    (fun file ->
      if is_input file then
        raise
          (Source.Error
             (Printf.sprintf "%s would be overwritten by its mock" file)))
    (Filename.concat out manifest :: files);
  List.iter
    (fun name ->
      let file = Filename.concat out name in
      if Sys.file_exists file && not (is_input file) then Sys.remove file)
    (previous_outputs ~out);
  write
    (Filename.concat out manifest)
    (String.concat "" (List.map (fun f -> Filename.basename f ^ "\n") files))

let warn msg = Printf.eprintf "mockerface: warning: %s\n" msg

module Runtime = Mockerface.Runtime
module Hooks = Mockerface.Hooks

(* The runtime the hooks compile against: the first [mockerface_runtime.cmi]
   on the load path they are compiled with, [out] (without the files the
   previous run wrote there) then the [-I] directories. It must be this
   mockerface's. [None]: none, this run writes one. *)
let find_runtime ocamlc ~out ~includes =
  let cmi = Runtime.file_name ^ ".cmi" in
  let same_dir a b =
    try Unix.realpath a = Unix.realpath b with Unix.Unix_error _ -> a = b
  in
  let dirs =
    (* A runtime the previous run wrote into [out] is about to be removed,
       also when [-I] names [out]. *)
    if List.mem cmi (previous_outputs ~out) then
      List.filter (fun d -> not (same_dir d out)) includes
    else out :: includes
  in
  match
    List.find_opt (fun d -> Sys.file_exists (Filename.concat d cmi)) dirs
  with
  | None -> None
  | Some dir ->
      let file = Filename.concat dir cmi in
      if Runtime.crc file <> Runtime.expected_crc ocamlc then
        raise
          (Source.Error
             (Printf.sprintf
                "`%s` is not this mockerface's runtime (another version, \
                 edited, or compiled without -no-keep-locs); %s"
                file
                (if dir = out then "remove it"
                 else Printf.sprintf "regenerate `%s` or drop `-I %s`" dir dir)));
      Some file

(* The units whose hooks cannot be generated: those the hooks themselves
   need, and mockerface's own. *)
let check_hookable (s : Source.t) =
  let reserved = String.starts_with ~prefix:(Hooks.companion_name "") in
  if Ocamlc.nopervasives s.name || s.name = Runtime.name || reserved s.name then
    raise
      (Source.Error
         (Printf.sprintf "%s (%s) cannot be given hooks: %s" s.name s.file
            (if Ocamlc.nopervasives s.name then "the hooks depend on it"
             else "the name is mockerface's own")))

let setup_env ~opens name =
  Clflags.nopervasives := Ocamlc.nopervasives name;
  Clflags.open_modules :=
    if Ocamlc.nopervasives name then []
    else List.rev (List.filter (fun m -> m <> name) opens);
  Compmisc.initial_env ()

let run stubs hooks includes opens exe out inputs =
  let ocamlc =
    { Ocamlc.exe; includes; opens; nostdlib = false; nopervasives = false }
  in
  Ocamlc.check_version ~tool:"mockerface" ocamlc;
  init_load_path includes;
  let sources = List.concat_map Source.load inputs in
  let seen = Hashtbl.create 16 in
  List.iter
    (fun (s : Source.t) ->
      match Hashtbl.find_opt seen s.name with
      | Some file ->
          raise
            (Source.Error
               (Printf.sprintf "module %s is given twice (%s and %s)" s.name
                  file s.file))
      | None -> Hashtbl.add seen s.name s.file)
    sources;
  if hooks then List.iter check_hookable sources;
  let order = Deps.order ~opens ~maps:(real_maps opens sources) sources in
  let source name = List.find (fun (s : Source.t) -> s.name = name) sources in
  let base name = Filename.concat out (Source.file_name name) in
  let runtime = if hooks then find_runtime ocamlc ~out ~includes else None in
  let write_runtime = hooks && runtime = None in
  mkdir_p out;
  replace_outputs ~out ~inputs
    ((if write_runtime then
        List.map
          (( ^ ) (Filename.concat out Runtime.file_name))
          [ ".ml"; ".cmi"; ".cmo" ]
      else [])
    @ List.concat_map
        (fun name ->
          List.map
            (( ^ ) (base name))
            ([ ".mli"; ".cmi" ]
            @ if stubs || hooks then [ ".ml"; ".cmo" ] else [])
          @
          if hooks then
            List.map
              (( ^ ) (base (Hooks.companion_name name)))
              [ ".ml"; ".cmi"; ".cmo" ]
          else [])
        order);
  (* Level 1: one .mli and .cmi per module. *)
  List.iter
    (fun name ->
      let mli = base name ^ ".mli" in
      write mli (Mockdir.text (source name));
      Ocamlc.compile ocamlc ~dir:out ~name mli)
    order;
  (* Level 2: failing stubs, generated from the compiled interfaces. *)
  if stubs then begin
    init_load_path (out :: includes);
    List.iter
      (fun name ->
        let env = setup_env ~opens name in
        let cmi = Cmi_format.read_cmi (base name ^ ".cmi") in
        let stub = Mockerface.Stubs.structure env ~name cmi.cmi_sign in
        List.iter
          (fun v -> warn (Mockerface.Stubs.message ~unit:name v))
          stub.raising;
        let ml = base name ^ ".ml" in
        write ml stub.text;
        Ocamlc.compile ocamlc ~dir:out ~name ml)
      order
  end;
  (* Hooks: the runtime, unless one was found, then a companion and an
     implementation per module. *)
  if hooks then begin
    if write_runtime then Runtime.compile ocamlc ~dir:out;
    init_load_path (out :: includes);
    List.iter
      (fun name ->
        let env = setup_env ~opens name in
        let cmi = Cmi_format.read_cmi (base name ^ ".cmi") in
        let h = Hooks.generate env ~name cmi.cmi_sign in
        List.iter warn h.warnings;
        let companion = Hooks.companion_name name in
        let ml = base companion ^ ".ml" in
        write ml h.companion;
        Ocamlc.compile ocamlc ~dir:out ~name:companion ml;
        let ml = base name ^ ".ml" in
        write ml h.impl;
        Ocamlc.compile ocamlc ~dir:out ~name ml)
      order
  end

let mock stubs hooks includes opens exe out inputs =
  let fail msg =
    prerr_endline ("mockerface: error: " ^ msg);
    1
  in
  match run stubs hooks includes opens exe out inputs with
  | () -> 0
  | exception Source.Error msg -> fail msg
  | exception (Ocamlc.Error msg | Ocamlc.Cannot_run msg) -> fail msg
  | exception Printer.Unprintable msg -> fail msg
  | exception Mockerface.Stubs.Unsupported msg -> fail msg
  | exception Deps.Cycle names ->
      fail ("dependency cycle: " ^ String.concat " -> " names)
  | exception exn -> (
      match Location.error_of_exn exn with
      | Some (`Ok report) ->
          Location.print_report Format.err_formatter report;
          1
      | _ -> raise exn)

let main stubs hooks includes opens exe out inputs =
  if stubs && hooks then
    `Error (true, "--stubs and --hooks cannot be given together")
  else `Ok (mock stubs hooks includes opens exe out inputs)

open Cmdliner

let cmd =
  let stubs =
    Arg.(
      value & flag
      & info [ "stubs" ]
          ~doc:
            "Also write failing-stub implementations ($(i,x).ml, $(i,x).cmo). \
             A program always links against them (externals of C functions are \
             mocked as values); it starts unless a linked module holds a value \
             no stub can build (each is named in a warning); it fails at the \
             first call to a stub.")
  in
  let hooks =
    Arg.(
      value & flag
      & info [ "hooks" ]
          ~doc:
            "Write implementations whose functions a test configures and whose \
             calls they record ($(i,x).ml, $(i,x).cmo), with a companion \
             module $(b,Mockerface_hooks__)$(i,X) holding a hook per function \
             and per value, and $(b,mockerface_runtime.ml) unless a \
             $(b,mockerface_runtime.cmi) is found in $(b,-o) or $(b,-I) \
             directories, which must then be this mockerface's. A program \
             always links against them; it starts unless a linked module holds \
             a value with neither a dummy nor one set by a fixture (each is \
             named in a warning; inside a functor, applying it raises \
             instead); a function no test configured raises \
             $(b,Mockerface_runtime.Unconfigured). The hooks of a functor are \
             shared by its applications; their behaviours are functors over \
             its parameters. Items with no hook (operators, polymorphic \
             values, recursive modules...) are stubbed as with $(b,--stubs), \
             each named in a warning.")
  in
  let includes =
    Arg.(
      value & opt_all dir []
      & info [ "I" ] ~docv:"DIR"
          ~doc:"Add $(docv) to the load path when compiling the mocks.")
  in
  let opens =
    Arg.(
      value & opt_all string []
      & info [ "open" ] ~docv:"MODULE"
          ~doc:
            "Open $(docv) in every mock, as $(b,ocamlc -open) does; e.g. the \
             alias module of a dune wrapped library, for a $(b,.mli) that \
             refers to its siblings by their short names.")
  in
  let ocamlc =
    Arg.(
      value & opt string "ocamlc"
      & info [ "ocamlc" ] ~docv:"PATH"
          ~doc:
            "The compiler to run; it must be the version mockerface was built \
             with.")
  in
  let out =
    Arg.(
      required
      & opt (some string) None
      & info [ "o" ] ~docv:"DIR"
          ~doc:
            "Write the mocks into $(docv). The files written by the previous \
             run into $(docv) (listed in $(docv)/.mockerface) are removed \
             first; an input is never overwritten.")
  in
  let inputs =
    Arg.(
      non_empty & pos_all file []
      & info [] ~docv:"INPUT"
          ~doc:
            "A $(b,.mlo) (one mock per top-level $(b,module X : sig ... end)), \
             a $(b,.mli) or a $(b,.cmi).")
  in
  Cmd.make
    (Cmd.info "mockerface" ~version:Version.v
       ~doc:"Turn signatures into mock modules"
       ~exits:
         Cmd.Exit.
           [
             info ok ~doc:"on success.";
             info 1 ~doc:"on an error, reported on standard error.";
             info cli_error ~doc:"on a command-line error.";
             info internal_error ~doc:"on an unexpected internal error (a bug).";
           ])
    Term.(
      ret (const main $ stubs $ hooks $ includes $ opens $ ocamlc $ out $ inputs))

let () = exit (Cmd.eval' cmd)
