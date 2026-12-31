open Otterface_sig
open Otterface_outer

(* The commands after [--], separated by [--]. *)
let commands args =
  let rec go current acc = function
    | [] -> List.rev (List.rev current :: acc)
    | "--" :: rest -> go [] (List.rev current :: acc) rest
    | a :: rest -> go (a :: current) acc rest
  in
  let cmds = go [] [] args in
  if List.mem [] cmds then raise (Command.Error "an empty command between --");
  let cmds = List.map Command.parse cmds in
  let first = List.hd cmds in
  List.iteri
    (fun i (c : Command.t) ->
      if
        List.exists
          (fun (c' : Command.t) -> c'.name = c.name)
          (List.filteri (fun j _ -> j < i) cmds)
      then raise (Command.Error ("two commands compile the unit " ^ c.name));
      if c.exe <> first.exe then
        raise
          (Command.Error
             (Printf.sprintf "the commands run different compilers: %s and %s"
                first.exe c.exe)))
    cmds;
  cmds

(* [--interface UNIT=FILE]: a unit name, a [.mli], each unit once. *)
let interfaces_of given =
  List.iteri
    (fun i (unit, file) ->
      let error fmt =
        Printf.ksprintf
          (fun s ->
            raise
              (Command.Error
                 (Printf.sprintf "--interface %s=%s: %s" unit file s)))
          fmt
      in
      if not (Unit_info.is_unit_name unit) then
        error "%S is not a compilation unit name" unit;
      if Filename.extension file <> ".mli" then
        error "the interface must be a .mli file";
      if
        List.exists
          (fun (u, _) -> u = unit)
          (List.filteri (fun j _ -> j < i) given)
      then error "two interfaces for %s" unit)
    given;
  given

let run verbose mock_stdlib source_names interfaces output args =
  let log msg = if verbose then prerr_endline ("otterface: " ^ msg) in
  let cmds = commands args in
  let interfaces = interfaces_of interfaces in
  let mode = if mock_stdlib then Check.Full else Check.Default in
  List.iter
    (fun (unit, file) ->
      if List.mem unit (Check.real_units mode) then
        raise
          (Command.Error
             (Printf.sprintf
                "--interface %s=%s: %s is not mocked without --mock-stdlib" unit
                file unit)))
    interfaces;
  Ocamlc.check_version ~tool:"otterface"
    {
      Ocamlc.exe = (List.hd cmds).exe;
      includes = [];
      opens = [];
      nostdlib = false;
      nopervasives = false;
    };
  let work = Filename.temp_dir "otterface" "" in
  (* An interrupt is an exception, so that the work directory is removed as on
     any other exit. *)
  Sys.catch_break true;
  Sys.set_signal Sys.sigterm (Sys.Signal_handle (fun _ -> raise Sys.Break));
  Fun.protect
    ~finally:(fun () ->
      if Sys.getenv_opt "OTTERFACE_DEBUG" = None then Mockdir.remove_tree work
      else prerr_endline ("otterface: work directory kept: " ^ work))
    (fun () ->
      let t0 = Unix.gettimeofday () in
      (* One unit: its check and the mocks pruning starts from. *)
      let start ~log ~work cmd =
        let check = Check.create ~interfaces cmd mode ~work in
        (check, Prune.start ~log check)
      in
      (* Before any pruning: an interface written by hand for a unit that no
         starting mock is of is a mistake (a misspelt name, a stale option). *)
      let used started =
        List.iter
          (fun (unit, file) ->
            if not (List.exists (fun (m : Mock.t) -> m.name = unit) started)
            then
              raise
                (Command.Error
                   (Printf.sprintf "--interface %s=%s: %s does not depend on %s"
                      unit file
                      (match cmds with
                      | [ _ ] -> "the unit"
                      | _ -> "no unit of the library")
                      unit)))
          interfaces
      in
      (* The check of the outerface, its mocks, and the checks run before it
         (of each unit of a library): checks, and those rejected without
         compiling. *)
      let check, mocks, (before, rejected_before) =
        match cmds with
        | [ cmd ] ->
            let check, mocks = start ~log ~work cmd in
            used mocks;
            (check, Prune.run ~log check mocks, (0, 0))
        | _ ->
            (* A library: each unit alone, then the merge of their mocks,
               pruned again by checks of the whole library. *)
            let started =
              List.mapi
                (fun i (cmd : Command.t) ->
                  let log msg = log (cmd.name ^ ": " ^ msg) in
                  ( log,
                    start ~log
                      ~work:(Filename.concat work ("unit-" ^ string_of_int i))
                      cmd ))
                cmds
            in
            used (List.concat_map (fun (_, (_, mocks)) -> mocks) started);
            let units =
              List.map
                (fun (log, (check, mocks)) ->
                  (check, Prune.run ~log check mocks))
                started
            in
            let check =
              Check.library (List.map fst units)
                ~work:(Filename.concat work "library")
            in
            let mocks = Check.merge check (List.concat_map snd units) in
            log
              (Printf.sprintf "library %s: %d mock%s merged"
                 (String.concat " " (Check.units check))
                 (List.length mocks)
                 (if List.length mocks = 1 then "" else "s"));
            let mocks = Prune.start_merged ~log check mocks in
            ( check,
              Prune.run ~log check mocks,
              List.fold_left
                (fun (n, r) (c, _) ->
                  (n + Check.checks c, r + Check.rejected c))
                (0, 0) units )
      in
      let mocks = Check.order check mocks in
      Check.contract check mocks;
      log
        (Printf.sprintf "%d checks (%d rejected before compiling) in %.1f s"
           (before + Check.checks check)
           (rejected_before + Check.rejected check)
           (Unix.gettimeofday () -. t0));
      let source_names =
        if source_names then Some (Check.stdlib_aliases check) else None
      in
      let text = Mlo.print ?source_names ~used:(Check.used check) mocks in
      match output with
      | None -> print_string text
      | Some file -> Mockdir.write file text)

let main verbose mock_stdlib source_names interfaces output command =
  let fail msg =
    prerr_endline ("otterface: error: " ^ msg);
    1
  in
  match run verbose mock_stdlib source_names interfaces output command with
  | () -> 0
  | exception Sys.Break ->
      prerr_endline "otterface: interrupted";
      130
  | exception Command.Error msg -> fail msg
  | exception Check.Error msg -> fail msg
  | exception Source.Error msg -> fail msg
  | exception (Ocamlc.Error msg | Ocamlc.Cannot_run msg) -> fail msg
  | exception Printer.Unprintable msg -> fail msg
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
  let verbose =
    Arg.(
      value & flag
      & info [ "v"; "verbose" ]
          ~doc:"Report progress and the number of checks on standard error.")
  in
  let mock_stdlib =
    Arg.(
      value & flag
      & info [ "mock-stdlib" ]
          ~doc:
            "Mock $(b,Stdlib) and $(b,CamlinternalFormatBasics) too, and check \
             the unit with $(b,-nostdlib). By default they stay real, and only \
             the $(b,Stdlib__)$(i,X) modules the unit imports are mocked.")
  in
  let source_names =
    Arg.(
      value & flag
      & info [ "source-names" ]
          ~doc:
            "Name modules as sources do ($(b,List), $(b,Mylib.Helper)) instead \
             of by compilation unit ($(b,Stdlib__List), $(b,Mylib__Helper)): a \
             unit that a module alias of another names is printed in place of \
             that alias, and a unit of the standard library under its name in \
             $(b,Stdlib). Every path keeps its meaning. For reading: the mocks \
             that mockerface makes of such an outerface do not stand in for \
             the real interfaces.")
  in
  let interfaces =
    Arg.(
      value
      & opt_all (pair ~sep:'=' string file) []
      & info [ "interface" ] ~docv:"UNIT=FILE"
          ~doc:
            "Use $(i,FILE), a $(b,.mli) written by hand, as the interface of \
             the dependency $(i,UNIT) instead of the one printed from its \
             $(b,.cmi), for an interface otterface cannot print or reproduce. \
             It is checked like any mock (the real interface must match it, \
             and the unit must resolve every name as before) and shrunk like \
             one; in the outerface, its signature starts with \
             $(b,[@@@otterface.supplied]). Repeatable.")
  in
  let output =
    Arg.(
      value
      & opt (some string) None
      & info [ "o" ] ~docv:"FILE"
          ~doc:"Write the outerface to $(docv) instead of standard output.")
  in
  let command =
    Arg.(
      non_empty & pos_all string []
      & info [] ~docv:"COMMAND"
          ~doc:
            "The command that compiles the unit, after $(b,--): the compiler, \
             its flags and one implementation source, e.g. as printed by \
             $(b,dune rules). The command must succeed. It is run from the \
             current directory, which stays on its load path unless it has \
             $(b,-nocwd). Several commands, separated by $(b,--), make a \
             library: every command of its units, its alias module included, \
             with one compiler.")
  in
  Cmd.make
    (Cmd.info "otterface" ~version:Version.v
       ~doc:"Infer the outerface of an OCaml compilation unit or library"
       ~man:
         [
           `S Manpage.s_description;
           `P
             "Otterface infers what a unit uses from other modules: a cut-down \
              signature per dependency, written as a $(b,.mlo) file. It mocks \
              the interfaces the unit imports, then shrinks the mocks for as \
              long as the unit compiles against them alone, with every name \
              resolving to the same item at the same type as against the real \
              ones, and each real interface still matches its mock.";
           `P
             "Given the commands of every unit of a library, it infers the \
              library's outerface: what the library needs from other \
              libraries, its own units left out. Each unit's outerface is \
              inferred, they are merged, and the merge is shrunk again for as \
              long as the units, compiled in order against the mocks, resolve \
              every name as before.";
         ]
       ~exits:
         Cmd.Exit.
           [
             info ok ~doc:"on success.";
             info 1 ~doc:"on an error, reported on standard error.";
             info 130 ~doc:"when interrupted (SIGINT or SIGTERM).";
             info cli_error ~doc:"on a command-line error.";
             info internal_error ~doc:"on an unexpected internal error (a bug).";
           ])
    Term.(
      const main $ verbose $ mock_stdlib $ source_names $ interfaces $ output
      $ command)

let () = exit (Cmd.eval' cmd)
