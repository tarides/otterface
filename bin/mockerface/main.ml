open Otterface_sig

let write file text =
  Out_channel.with_open_bin file (fun oc -> output_string oc text)

let rec mkdir_p dir =
  if not (Sys.file_exists dir) then begin
    mkdir_p (Filename.dirname dir);
    Sys.mkdir dir 0o755
  end

let init_load_path dirs =
  Clflags.include_dirs := List.rev dirs;
  Compmisc.init_path ~auto_include:Load_path.no_auto_include ()

(* The real modules opened in every mock ([Stdlib], and the [-open] ones), as
   alias maps for dependency ordering, unless they are mocked themselves. *)
let real_maps opens sources =
  List.concat_map
    (fun name ->
      if List.exists (fun (s : Source.t) -> s.name = name) sources then []
      else
        match Load_path.find (Source.file_name name ^ ".cmi") with
        | file ->
            List.map
              (fun (s : Source.t) -> (s.name, s.signature))
              (Source.load file)
        | exception Not_found -> [])
    ("Stdlib" :: opens)

(* The files of the previous run in [out], listed in [manifest], are removed
   first, so that a mock left over from an earlier input does not make a unit
   compile against a module it no longer has. *)
let manifest = ".mockerface"

let canonical file =
  Filename.concat
    (Unix.realpath (Filename.dirname file))
    (Filename.basename file)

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
  let listed = Filename.concat out manifest in
  if Sys.file_exists listed then
    In_channel.with_open_text listed In_channel.input_lines
    |> List.iter (fun name ->
        let file = Filename.concat out name in
        if
          name <> ""
          && Filename.basename name = name
          && Sys.file_exists file
          && not (is_input file)
        then Sys.remove file);
  write listed
    (String.concat "" (List.map (fun f -> Filename.basename f ^ "\n") files))

let warn (v : Mockerface.Stubs.raising) ~unit =
  Printf.eprintf
    "mockerface: warning: no value for %s : %s; it raises Assert_failure when %s\n"
    v.path v.ty
    (match v.functor_ with
    | Some f -> f ^ " is applied"
    | None -> unit ^ " is initialised")

let run stubs includes opens exe out inputs =
  let ocamlc = { Ocamlc.exe; includes; opens } in
  Ocamlc.check_version ocamlc;
  mkdir_p out;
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
  let order = Deps.order ~opens ~maps:(real_maps opens sources) sources in
  let source name = List.find (fun (s : Source.t) -> s.name = name) sources in
  let base name = Filename.concat out (Source.file_name name) in
  replace_outputs ~out ~inputs
    (List.concat_map
       (fun name ->
         List.map
           (( ^ ) (base name))
           ([ ".mli"; ".cmi" ] @ if stubs then [ ".ml"; ".cmo" ] else []))
       order);
  (* Level 1: one .mli and .cmi per module. *)
  List.iter
    (fun name ->
      let mli = base name ^ ".mli" in
      write mli
        (Format.asprintf "%a@." Pprintast.signature (source name).signature);
      Ocamlc.compile ocamlc ~dir:out ~name mli)
    order;
  (* Level 2: failing stubs, generated from the compiled interfaces. *)
  if stubs then begin
    init_load_path (out :: includes);
    List.iter
      (fun name ->
        Clflags.nopervasives := Ocamlc.nopervasives name;
        Clflags.open_modules :=
          if Ocamlc.nopervasives name then []
          else List.rev (List.filter (fun m -> m <> name) opens);
        let env = Compmisc.initial_env () in
        let cmi = Cmi_format.read_cmi (base name ^ ".cmi") in
        let stub = Mockerface.Stubs.structure env ~name cmi.cmi_sign in
        List.iter (warn ~unit:name) stub.raising;
        let ml = base name ^ ".ml" in
        write ml stub.text;
        Ocamlc.compile ocamlc ~dir:out ~name ml)
      order
  end

let main stubs includes opens exe out inputs =
  let fail msg =
    prerr_endline ("mockerface: error: " ^ msg);
    1
  in
  match run stubs includes opens exe out inputs with
  | () -> 0
  | exception Source.Error msg -> fail msg
  | exception Ocamlc.Error msg -> fail msg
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
    (Cmd.info "mockerface" ~doc:"Turn signatures into mock modules"
       ~exits:
         Cmd.Exit.
           [
             info ok ~doc:"on success.";
             info 1 ~doc:"on an error, reported on standard error.";
             info cli_error ~doc:"on a command-line error.";
             info internal_error ~doc:"on an unexpected internal error (a bug).";
           ])
    Term.(const main $ stubs $ includes $ opens $ ocamlc $ out $ inputs)

let () = exit (Cmd.eval' cmd)
