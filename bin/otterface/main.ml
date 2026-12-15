open Otterface_sig
open Otterface_outer

let run verbose mock_stdlib output command =
  let log msg = if verbose then prerr_endline ("otterface: " ^ msg) in
  let cmd = Command.parse command in
  Ocamlc.check_version ~tool:"otterface"
    { Ocamlc.exe = cmd.exe; includes = []; opens = []; nostdlib = false };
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
      let mode = if mock_stdlib then Check.Full else Check.Default in
      let check = Check.create cmd mode ~work in
      let mocks = Prune.start ~log check in
      let mocks = Check.order check (Prune.run ~log check mocks) in
      Check.contract check mocks;
      log
        (Printf.sprintf "%d checks in %.1f s" (Check.checks check)
           (Unix.gettimeofday () -. t0));
      let text = Mlo.print ~used:(Check.reference check).used mocks in
      match output with
      | None -> print_string text
      | Some file -> Mockdir.write file text)

let main verbose mock_stdlib output command =
  let fail msg =
    prerr_endline ("otterface: error: " ^ msg);
    1
  in
  match run verbose mock_stdlib output command with
  | () -> 0
  | exception Sys.Break ->
      prerr_endline "otterface: interrupted";
      130
  | exception Command.Error msg -> fail msg
  | exception Check.Error msg -> fail msg
  | exception Source.Error msg -> fail msg
  | exception Ocamlc.Error msg -> fail msg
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
             $(b,-nocwd).")
  in
  Cmd.make
    (Cmd.info "otterface"
       ~doc:"Infer the outerface of an OCaml compilation unit"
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
    Term.(const main $ verbose $ mock_stdlib $ output $ command)

let () = exit (Cmd.eval' cmd)
