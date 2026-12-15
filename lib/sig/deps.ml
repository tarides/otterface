module SSet = Misc.Stdlib.String.Set
module SMap = Misc.Stdlib.String.Map

exception Cycle of string list

let with_no_alias_deps f =
  let saved = !Clflags.no_alias_deps in
  Clflags.no_alias_deps := true;
  Fun.protect ~finally:(fun () -> Clflags.no_alias_deps := saved) f

let module_map entries =
  List.fold_left
    (fun acc (name, signature) ->
      let map = Depend.add_signature_binding SMap.empty signature in
      let node =
        Depend.weaken_map (SSet.singleton name) (Depend.make_node map)
      in
      SMap.add name node acc)
    SMap.empty entries

let direct_deps module_map ~opens ~is_mock (s : Source.t) =
  Depend.free_structure_names := SSet.empty;
  let bound =
    if Ocamlc.nopervasives s.name then module_map
    else
      List.fold_left
        (fun bound m -> Depend.open_module bound (Longident.Lident m))
        module_map
        ("Stdlib" :: List.filter (fun m -> m <> s.name) opens)
  in
  Depend.add_signature bound s.signature;
  SSet.elements !Depend.free_structure_names
  |> List.filter (fun n -> n <> s.name && is_mock n)

let deps ~opens ~maps ~is_mock sources =
  with_no_alias_deps (fun () ->
      let map =
        module_map
          (maps @ List.map (fun (s : Source.t) -> (s.name, s.signature)) sources)
      in
      List.map
        (fun (s : Source.t) -> (s.name, direct_deps map ~opens ~is_mock s))
        sources)

let externals ?(opens = []) ~maps sources =
  let names = List.map (fun (s : Source.t) -> s.name) sources in
  deps ~opens ~maps ~is_mock:(fun n -> not (List.mem n names)) sources
  |> List.concat_map snd |> List.sort_uniq compare

let graph ?(opens = []) ~maps sources =
  let names = List.map (fun (s : Source.t) -> s.name) sources in
  deps ~opens ~maps ~is_mock:(fun n -> List.mem n names) sources

let order ?(opens = []) ~maps sources =
  let names = List.map (fun (s : Source.t) -> s.name) sources in
  let is_mock n = List.mem n names in
  let deps = deps ~opens ~maps ~is_mock sources in
  let state = Hashtbl.create 16 in
  let sorted = ref [] in
  let rec visit stack name =
    match Hashtbl.find_opt state name with
    | Some `Done -> ()
    | Some `Visiting ->
        let rec upto = function
          | [] -> []
          | n :: rest -> if n = name then [ n ] else n :: upto rest
        in
        raise (Cycle (List.rev (name :: upto stack)))
    | None ->
        Hashtbl.replace state name `Visiting;
        List.iter (visit (name :: stack)) (List.assoc name deps);
        Hashtbl.replace state name `Done;
        sorted := name :: !sorted
  in
  List.iter (visit []) names;
  List.rev !sorted
