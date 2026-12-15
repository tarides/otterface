type t = { name : string; file : string; signature : Parsetree.signature }

exception Error of string

let error fmt = Printf.ksprintf (fun s -> raise (Error s)) fmt

let parse_interface ~file text =
  let lexbuf = Lexing.from_string text in
  Location.init lexbuf file;
  Parse.interface lexbuf

let read_file file = In_channel.with_open_bin file In_channel.input_all

let module_name file =
  String.capitalize_ascii Filename.(remove_extension (basename file))

let file_name name = String.uncapitalize_ascii name

let item_line (item : Parsetree.signature_item) =
  item.psig_loc.loc_start.pos_lnum

let of_mlo file =
  let items = parse_interface ~file (read_file file) in
  List.filter_map
    (fun (item : Parsetree.signature_item) ->
      match item.psig_desc with
      | Psig_module
          {
            pmd_name = { txt = Some name; _ };
            pmd_type = { pmty_desc = Pmty_signature signature; _ };
            _;
          } ->
          Some { name; file; signature }
      | Psig_attribute _ -> None
      | _ ->
          error
            "%s:%d: only `module X : sig ... end` items are allowed at the top \
             level of a .mlo"
            file (item_line item))
    items

let of_mli file =
  [
    {
      name = module_name file;
      file;
      signature = parse_interface ~file (read_file file);
    };
  ]

let of_cmi file =
  let cmi = Cmi_format.read_cmi file in
  let env = Compmisc.initial_env () in
  let text = Printer.signature env (Printer.unshadow env cmi.cmi_sign) in
  [
    {
      name = cmi.cmi_name;
      file;
      signature = parse_interface ~file:(file ^ " (printed)") text;
    };
  ]

let load file =
  match Filename.extension file with
  | ".mlo" -> of_mlo file
  | ".mli" -> of_mli file
  | ".cmi" -> of_cmi file
  | ext ->
      error "%s: unsupported input %S (expected .mlo, .mli or .cmi)" file ext
