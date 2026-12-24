type t = {
  exe : string;
  includes : string list;
  opens : string list;
  nostdlib : bool;
  nopervasives : bool;
}

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

let check_version ~tool t =
  let command = Filename.quote_command t.exe [ "-version" ] in
  let ic = Unix.open_process_in command in
  let version = In_channel.input_line ic in
  match (Unix.close_process_in ic, version) with
  | Unix.WEXITED 0, Some v when String.trim v = Sys.ocaml_version -> ()
  | Unix.WEXITED 0, Some v ->
      error "%s -version printed %S, but %s was built with OCaml %s" t.exe
        (String.trim v) tool Sys.ocaml_version
  | _ -> error "cannot run %s -version" t.exe

let nopervasives name = name = "Stdlib" || name = "CamlinternalFormatBasics"

let run ?(quiet = false) exe args =
  let command =
    if quiet then
      Filename.quote_command exe args ~stdout:Filename.null
        ~stderr:Filename.null
    else Filename.quote_command exe args
  in
  Sys.command command

let capture exe args =
  let out = Filename.temp_file "ocamlc" ".out" in
  Fun.protect
    ~finally:(fun () -> Sys.remove out)
    (fun () ->
      let status =
        Sys.command (Filename.quote_command exe args ~stdout:out ~stderr:out)
      in
      (status, In_channel.with_open_bin out In_channel.input_all))

let compile ?(quiet = false) ?(flags = []) t ~dir ~name file =
  let args =
    [ "-c"; "-nocwd"; "-no-alias-deps"; "-w"; "-a" ]
    @ flags @ [ "-I"; dir ]
    @ (if t.nostdlib then [ "-nostdlib" ] else [])
    @ List.concat_map (fun d -> [ "-I"; d ]) t.includes
    @ (if t.nopervasives || nopervasives name then [ "-nopervasives" ]
       else
         List.concat_map
           (fun m -> if m = name then [] else [ "-open"; m ])
           t.opens)
    @ [ file ]
  in
  if quiet then
    match capture t.exe args with
    | 0, _ -> ()
    | n, output ->
        error "%s failed on %s (exit status %d):\n%s" t.exe file n
          (String.trim output)
  else
    match run t.exe args with
    | 0 -> ()
    | n -> error "%s failed on %s (exit status %d)" t.exe file n
