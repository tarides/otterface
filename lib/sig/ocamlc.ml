type t = { exe : string; includes : string list; opens : string list }

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

let check_version t =
  let command = Filename.quote_command t.exe [ "-version" ] in
  let ic = Unix.open_process_in command in
  let version = In_channel.input_line ic in
  match (Unix.close_process_in ic, version) with
  | Unix.WEXITED 0, Some v when String.trim v = Sys.ocaml_version -> ()
  | Unix.WEXITED 0, Some v ->
      error "%s -version printed %S, but mockerface was built with OCaml %s"
        t.exe (String.trim v) Sys.ocaml_version
  | _ -> error "cannot run %s -version" t.exe

let nopervasives name = name = "Stdlib" || name = "CamlinternalFormatBasics"

let compile t ~dir ~name file =
  let args =
    [ "-c"; "-nocwd"; "-no-alias-deps"; "-w"; "-a"; "-I"; dir ]
    @ List.concat_map (fun d -> [ "-I"; d ]) t.includes
    @ (if nopervasives name then [ "-nopervasives" ]
       else
         List.concat_map
           (fun m -> if m = name then [] else [ "-open"; m ])
           t.opens)
    @ [ file ]
  in
  match Sys.command (Filename.quote_command t.exe args) with
  | 0 -> ()
  | n -> error "%s failed on %s (exit status %d)" t.exe file n
