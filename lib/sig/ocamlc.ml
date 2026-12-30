type t = {
  exe : string;
  includes : string list;
  opens : string list;
  nostdlib : bool;
  nopervasives : bool;
}

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

(* Started directly, not through a shell: otterface compiles thousands of
   times per unit, and a shell would start one more process each time. *)
let start exe args ~stdout ~stderr =
  match
    Unix.create_process exe
      (Array.of_list (exe :: args))
      Unix.stdin stdout stderr
  with
  | pid -> pid
  | exception Unix.Unix_error (e, _, _) ->
      error "cannot run %s: %s" exe (Unix.error_message e)

(* The exit status, or 255 when a signal ended the process, as
   [Sys.command] answers. *)
let rec wait pid =
  match Unix.waitpid [] pid with
  | _, Unix.WEXITED n -> n
  | _, (Unix.WSIGNALED _ | Unix.WSTOPPED _) -> 255
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> wait pid

let run ?(quiet = false) exe args =
  if quiet then
    let null = Unix.openfile Filename.null [ Unix.O_WRONLY; O_CLOEXEC ] 0 in
    Fun.protect
      ~finally:(fun () -> Unix.close null)
      (fun () -> wait (start exe args ~stdout:null ~stderr:null))
  else begin
    (* What this process printed comes before what the compiler prints. *)
    flush stdout;
    flush stderr;
    wait (start exe args ~stdout:Unix.stdout ~stderr:Unix.stderr)
  end

let capture exe args =
  let r, w = Unix.pipe ~cloexec:true () in
  let ic = Unix.in_channel_of_descr r in
  Fun.protect
    ~finally:(fun () -> close_in_noerr ic)
    (fun () ->
      let pid =
        (* Closed before reading: the output ends when the child closes its
           copy of the pipe. *)
        Fun.protect
          ~finally:(fun () -> Unix.close w)
          (fun () -> start exe args ~stdout:w ~stderr:w)
      in
      let output = In_channel.input_all ic in
      (wait pid, output))

let check_version ~tool t =
  match capture t.exe [ "-version" ] with
  | 0, output -> (
      match String.trim (List.hd (String.split_on_char '\n' output)) with
      | v when v = Sys.ocaml_version -> ()
      | "" -> error "%s -version printed nothing" t.exe
      | v ->
          error "%s -version printed %S, but %s was built with OCaml %s" t.exe v
            tool Sys.ocaml_version)
  | _ -> error "cannot run %s -version" t.exe

let nopervasives name = name = "Stdlib" || name = "CamlinternalFormatBasics"

let compile ?(quiet = false) t ~dir ~name file =
  let args =
    [ "-c"; "-nocwd"; "-no-alias-deps"; "-no-keep-locs"; "-w"; "-a"; "-I"; dir ]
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
