let write file text =
  Out_channel.with_open_bin file (fun oc -> output_string oc text)

let rec mkdir_p dir =
  if not (Sys.file_exists dir) then begin
    mkdir_p (Filename.dirname dir);
    Sys.mkdir dir 0o755
  end

let rec remove_tree path =
  if Sys.file_exists path then
    if Sys.is_directory path then begin
      Array.iter
        (fun name -> remove_tree (Filename.concat path name))
        (Sys.readdir path);
      Sys.rmdir path
    end
    else Sys.remove path

let init_load_path ?(nostdlib = false) dirs =
  Clflags.no_std_include := nostdlib;
  Clflags.include_dirs := List.rev dirs;
  Compmisc.init_path ~auto_include:Load_path.no_auto_include ()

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

let text (s : Source.t) =
  Format.asprintf "%a@." Source.print_signature s.signature

exception Failed of string * string

type t = {
  ocamlc : Ocamlc.t;
  place : string -> string;
  compiled : (string, string * string list) Hashtbl.t;
  compilations : (string, int) Hashtbl.t;
  mutable count : int;  (** Compilations so far. *)
}

let create ocamlc ~place =
  {
    ocamlc;
    place;
    compiled = Hashtbl.create 16;
    compilations = Hashtbl.create 16;
    count = 0;
  }

let compilation t name = Hashtbl.find_opt t.compilations name

let base t name =
  let dir = t.place name in
  mkdir_p dir;
  Filename.concat dir (Source.file_name name)

let cmi t name = base t name ^ ".cmi"

let forget t name =
  Hashtbl.remove t.compiled name;
  Hashtbl.remove t.compilations name;
  List.iter
    (fun ext ->
      let file = base t name ^ ext in
      if Sys.file_exists file then Sys.remove file)
    [ ".mli"; ".cmi" ]

let compile ?quiet t mocks =
  let names = List.map (fun (n, _, _) -> n) mocks in
  let removed =
    Hashtbl.fold
      (fun name _ acc -> if List.mem name names then acc else name :: acc)
      t.compiled []
  in
  List.iter (forget t) removed;
  (* A module is recompiled when its text changed, or when a module it
     depends on, now or when it was last compiled, was recompiled or
     removed: its .cmi records that module's digest. *)
  let stale changed (name, text, deps) =
    match Hashtbl.find_opt t.compiled name with
    | Some (text', deps') ->
        text' <> text || List.exists (fun d -> List.mem d changed) (deps @ deps')
    | None -> true
  in
  let rec go changed = function
    | [] -> changed
    | ((name, text, deps) as mock) :: rest ->
        if not (stale changed mock) then go changed rest
        else begin
          forget t name;
          let mli = base t name ^ ".mli" in
          write mli text;
          match
            Ocamlc.compile ?quiet t.ocamlc ~dir:(t.place name) ~name mli
          with
          | () ->
              Hashtbl.replace t.compiled name (text, deps);
              t.count <- t.count + 1;
              Hashtbl.replace t.compilations name t.count;
              go (name :: changed) rest
          | exception Ocamlc.Error msg ->
              (* The modules after it are not compiled now; those that the
                 modules recompiled so far make stale are forgotten, or the
                 next call would take their .cmi as up to date. *)
              ignore
                (List.fold_left
                   (fun changed m ->
                     let n, _, _ = m in
                     if stale changed m then begin
                       forget t n;
                       n :: changed
                     end
                     else changed)
                   (name :: changed) rest);
              raise (Failed (name, msg))
        end
  in
  List.filter (fun n -> List.mem n names) (go removed mocks)
