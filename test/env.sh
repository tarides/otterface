# Sourced before every cram test (setup_scripts in test/*/dune).
# A native Windows ocamlc ends its lines with CRLF, and a Cygwin shell keeps
# the CR in $(...): the compiler's answers, without it.
OCAML_WHERE=$(ocamlc -where | tr -d '\r')
# Under Cygwin, with forward slashes, which a glob needs:
# "$OCAML_WHERE"/stdlib__*.cmi does not expand on D:\a\...\ocaml.
if command -v cygpath > /dev/null 2>&1; then
  OCAML_WHERE=$(cygpath -m "$OCAML_WHERE")
fi
OCAML_VERSION=$(ocamlc -version | tr -d '\r')
OCAML_AFL=$(ocamlc -config-var afl_instrument | tr -d '\r')
