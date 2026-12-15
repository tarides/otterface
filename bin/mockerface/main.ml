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
  Compmisc.init_path ~auto_include:Load_path.no_auto_include ();
  Env.reset_cache ()

(* The real Stdlib, as an alias map for dependency ordering, unless mocked. *)
let stdlib_map sources =
  if List.exists (fun (s : Source.t) -> s.name = "Stdlib") sources then []
  else
    match Load_path.find "stdlib.cmi" with
    | file ->
        List.map
          (fun (s : Source.t) -> (s.name, s.signature))
          (Source.load file)
    | exception Not_found -> []

let run stubs includes exe out inputs =
  let ocamlc = { Ocamlc.exe; includes } in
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
  let order = Deps.order ~maps:(stdlib_map sources) sources in
  let source name = List.find (fun (s : Source.t) -> s.name = name) sources in
  let base name = Filename.concat out (Source.file_name name) in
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
        let env = Compmisc.initial_env () in
        let cmi = Cmi_format.read_cmi (base name ^ ".cmi") in
        let stub = Mockerface.Stubs.structure env ~name cmi.cmi_sign in
        List.iter
          (fun v ->
            Printf.eprintf
              "mockerface: warning: no value for %s; it raises Assert_failure \
               when %s is initialised\n"
              v name)
          stub.raising;
        let ml = base name ^ ".ml" in
        write ml stub.text;
        Ocamlc.compile ocamlc ~dir:out ~name ml)
      order
  end

let main stubs includes exe out inputs =
  let fail msg =
    prerr_endline ("mockerface: error: " ^ msg);
    1
  in
  match run stubs includes exe out inputs with
  | () -> 0
  | exception Source.Error msg -> fail msg
  | exception Ocamlc.Error msg -> fail msg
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
             A program always links against them; it starts unless a linked \
             module holds a value no stub can build (each is named in a \
             warning); it fails at the first call to a stub.")
  in
  let includes =
    Arg.(
      value & opt_all dir []
      & info [ "I" ] ~docv:"DIR"
          ~doc:"Add $(docv) to the load path when compiling the mocks.")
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
      & info [ "o" ] ~docv:"DIR" ~doc:"Write the mocks into $(docv).")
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
    (Cmd.info "mockerface" ~doc:"Turn signatures into mock modules")
    Term.(const main $ stubs $ includes $ ocamlc $ out $ inputs)

let () = exit (Cmd.eval' cmd)
