(* faithful [-I DIR]... MOCK.cmi...: every mock (a .cmi of mockerface's level
   1) is equivalent to the real interface of the same file name, found in the
   -I directories: each includes the other (Includemod).

   The real interface's externals of C functions are demoted to values
   first, as Source.load does: a mock declares them with [val]. Prints the
   number of interfaces checked, or each one that differs with the
   compiler's report, and exits 1 if one does. *)

let demote =
  let rec signature s = List.map item s
  and item = function
    | Types.Sig_value (id, ({ val_kind = Val_prim p; _ } as vd), vis)
      when not (String.starts_with ~prefix:"%" p.prim_name) ->
        Types.Sig_value (id, { vd with val_kind = Val_reg }, vis)
    | Sig_module (id, pres, md, rs, vis) ->
        Sig_module
          (id, pres, { md with md_type = module_type md.md_type }, rs, vis)
    | Sig_modtype (id, mtd, vis) ->
        Sig_modtype
          (id, { mtd with mtd_type = Option.map module_type mtd.mtd_type }, vis)
    | item -> item
  and module_type = function
    | Types.Mty_signature s -> Types.Mty_signature (signature s)
    | Mty_functor (Named (id, p), r) ->
        Mty_functor (Named (id, module_type p), module_type r)
    | Mty_functor (Unit, r) -> Mty_functor (Unit, module_type r)
    | (Mty_ident _ | Mty_alias _) as m -> m
  in
  signature

let report exn =
  match Location.error_of_exn exn with
  | Some (`Ok report) -> Format.asprintf "%a" Location.print_report report
  | _ -> Printexc.to_string exn

let () =
  let dirs = ref [] and mocks = ref [] in
  Arg.parse
    [ ("-I", Arg.String (fun d -> dirs := d :: !dirs), "DIR real interfaces") ]
    (fun f -> mocks := f :: !mocks)
    "faithful [-I DIR]... MOCK.cmi...";
  let mocks = List.rev !mocks and dirs = List.rev !dirs in
  Warnings.parse_alert_option "-all";
  ignore (Warnings.parse_options false "-a");
  Clflags.include_dirs := dirs;
  Compmisc.init_path ~auto_include:Load_path.no_auto_include ();
  let env = Compmisc.initial_env () in
  let real file =
    match
      List.find_opt Sys.file_exists
        (List.map (fun d -> Filename.concat d file) dirs)
    with
    | Some f -> f
    | None ->
        Printf.eprintf "faithful: no real %s\n" file;
        exit 2
  in
  let sign f = (Cmi_format.read_cmi f).cmi_sign in
  let differ =
    List.filter_map
      (fun path ->
        let file = Filename.basename path in
        let mock = sign path and real = demote (sign (real file)) in
        let check what a b =
          match Includemod.signatures env ~mark:false a b with
          | _ -> None
          | exception exn ->
              Some (Printf.sprintf "%s: %s\n%s" file what (report exn))
        in
        match
          check "the real interface does not include its mock" real mock
        with
        | Some e -> Some e
        | None -> check "the mock does not include its real interface" mock real)
      mocks
  in
  List.iter print_string differ;
  Printf.printf "%d interfaces, %d not equivalent to their mock\n"
    (List.length mocks) (List.length differ);
  if differ <> [] then exit 1
