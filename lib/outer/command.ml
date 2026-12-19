type t = {
  exe : string;
  source : string;
  impl : bool;
  mli : string option;
  name : string;
  includes : string list;
  hidden : string list;
  opens : string list;
  nocwd : bool;
  flags : string list;
}

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

(* Flags without effect on typing, dropped; the second list takes an
   argument. *)
let dropped =
  [
    "-c";
    "-g";
    "-a";
    "-annot";
    "-bin-annot";
    "-bin-annot-occurrences";
    "-opaque";
    "-keep-locs";
    "-no-keep-locs";
    "-absname";
    "-no-absname";
    "-verbose";
    "-i";
    "-dtypes";
    "-dtimings";
    "-dprofile";
    (* Dumps: every check would print them. *)
    "-dsource";
    "-dparsetree";
    "-dtypedtree";
    "-dshape";
    "-drawlambda";
    "-dlambda";
    "-dinstr";
    "-dno-unique-ids";
    "-dunique-ids";
    "-dlocations";
    "-dno-locations";
  ]

let dropped_with_arg =
  [
    "-o";
    "-cmi-file";
    "-intf-suffix";
    "-w";
    "-warn-error";
    "-alert";
    "-color";
    "-error-style";
    "-stop-after";
    "-start-from";
    "-dump-dir";
  ]

(* Flags kept with their argument. *)
let kept_with_arg = [ "-for-pack"; "-runtime-variant"; "-nostdlib-dir" ]

let absolute file =
  if Filename.is_relative file then
    let rec drop_dot f =
      if String.starts_with ~prefix:"./" f then
        drop_dot (String.sub f 2 (String.length f - 2))
      else f
    in
    Filename.concat (Sys.getcwd ()) (drop_dot file)
  else file

let resolve exe =
  if String.contains exe '/' || (Sys.win32 && String.contains exe '\\') then
    absolute exe
  else
    let dirs =
      match Sys.getenv_opt "PATH" with
      | Some path -> String.split_on_char (if Sys.win32 then ';' else ':') path
      | None -> []
    in
    (* Windows finds [ocamlc] as [ocamlc.exe], and [ocamlc.byte] as
       [ocamlc.byte.exe]. *)
    let names =
      if
        Sys.win32
        && not (String.ends_with ~suffix:".exe" (String.lowercase_ascii exe))
      then [ exe; exe ^ ".exe" ]
      else [ exe ]
    in
    match
      List.find_map
        (fun d ->
          if d = "" then None
          else
            List.find_map
              (fun n ->
                let file = Filename.concat d n in
                if Sys.file_exists file then Some file else None)
              names)
        dirs
    with
    | Some file -> absolute file
    | None -> error "cannot find the compiler %s in PATH" exe

let unit_name file =
  let base = Filename.basename file in
  let base =
    match String.index_opt base '.' with
    | Some i -> String.sub base 0 i
    | None -> base
  in
  String.capitalize_ascii base

let parse = function
  | [] -> error "no compile command after --"
  | exe :: args ->
      let sources = ref [] and output = ref None in
      let includes = ref [] and hidden = ref [] and opens = ref [] in
      let flags = ref [] and nocwd = ref false in
      let rec go = function
        | [] -> ()
        | "-args" :: file :: rest ->
            go (Array.to_list (Arg.read_arg file) @ rest)
        | "-args0" :: file :: rest ->
            go (Array.to_list (Arg.read_arg0 file) @ rest)
        | "-nocwd" :: rest ->
            nocwd := true;
            go rest
        | ("-pp" | "-ppx") :: _ ->
            error
              "the command runs a preprocessor (-pp or -ppx); give otterface \
               the command that compiles the preprocessed file instead (dune: \
               -impl foo.pp.ml)"
        | "-intf" :: f :: _ ->
            error "%s is an interface; otterface needs an implementation" f
        | "-impl" :: f :: rest ->
            sources := (f, true) :: !sources;
            go rest
        | "-I" :: d :: rest ->
            includes := d :: !includes;
            go rest
        | "-H" :: d :: rest ->
            hidden := d :: !hidden;
            go rest
        | "-open" :: m :: rest ->
            opens := m :: !opens;
            go rest
        | "-o" :: o :: rest ->
            output := Some o;
            go rest
        | f :: _ :: rest when List.mem f dropped_with_arg -> go rest
        | f :: a :: rest when List.mem f kept_with_arg ->
            flags := a :: f :: !flags;
            go rest
        | f :: rest when List.mem f dropped -> go rest
        | f :: rest when String.length f > 1 && f.[0] = '-' ->
            flags := f :: !flags;
            go rest
        | f :: rest ->
            (match Filename.extension f with
            | ".ml" -> sources := (f, false) :: !sources
            | ".mli" ->
                error "%s is an interface; otterface needs an implementation" f
            | _ -> error "%s: not an OCaml implementation source (.ml)" f);
            go rest
      in
      go args;
      let source, impl =
        match !sources with
        | [ s ] -> s
        | [] -> error "the command compiles no implementation source"
        | _ -> error "the command compiles several sources; give it one"
      in
      let mli =
        let f = Filename.remove_extension source ^ ".mli" in
        if Sys.file_exists f then Some f else None
      in
      let name =
        match !output with Some o -> unit_name o | None -> unit_name source
      in
      if not (Unit_info.is_unit_name name) then
        error "%S is not a valid unit name" name;
      {
        exe = resolve exe;
        source;
        impl;
        mli;
        name;
        includes = List.rev !includes;
        hidden = List.rev !hidden;
        opens = List.rev !opens;
        nocwd = !nocwd;
        flags = List.rev !flags;
      }
