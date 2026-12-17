open Otterface_sig

let name = "Mockerface_runtime"
let file_name = Source.file_name name

(* Its digest must depend on this text alone: it is compiled without
   locations, [-open] or [-I]. *)
let source =
  {|(* The runtime of mockerface's hooks: one per program, shared by every
   directory of hooks linked into it. *)

exception Unconfigured of string

type seq = int

let counter = ref 0

let next () =
  incr counter;
  !counter

(* The applications of a functor, numbered from 1. *)
type instance = int

let instances () = ref 0

let new_instance r =
  incr r;
  !r

type ('call, 'behaviour) hook = {
  name : string;
  mutable behaviour : 'behaviour option;
  mutable log : 'call list;
}

let create name = { name; behaviour = None; log = [] }
let set h b = h.behaviour <- Some b

let reset h =
  h.behaviour <- None;
  h.log <- []

let record h c = h.log <- c :: h.log

let behaviour h =
  match h.behaviour with Some b -> b | None -> raise (Unconfigured h.name)

let calls h =
  let rec rev acc = function [] -> acc | c :: l -> rev (c :: acc) l in
  rev [] h.log

type 'a value = 'a option ref

let value x = ref (Some x)
let no_value () = ref None
let get r ~unset = match !r with Some v -> v | None -> unset ()
let raise = raise
|}

let compile ?quiet (ocamlc : Ocamlc.t) ~dir =
  let ml = Filename.concat dir (file_name ^ ".ml") in
  Mockdir.write ml source;
  Ocamlc.compile ?quiet ~flags:[ "-no-keep-locs" ]
    { ocamlc with opens = []; includes = [] }
    ~dir ~name ml

let crc cmi =
  let { Cmi_format.cmi_name; cmi_crcs; _ } = Cmi_format.read_cmi cmi in
  match List.assoc_opt cmi_name cmi_crcs with
  | Some (Some crc) -> crc
  | Some None | None -> failwith (cmi ^ ": no digest of its own")

let expected_crc ocamlc =
  let dir = Filename.temp_dir "mockerface" "runtime" in
  Fun.protect
    ~finally:(fun () -> Mockdir.remove_tree dir)
    (fun () ->
      compile ~quiet:true ocamlc ~dir;
      crc (Filename.concat dir (file_name ^ ".cmi")))
