#!/bin/sh
# Otterface on its own units and libraries, and on a library over
# compiler-libs; not part of runtest (test/self/dune).
#
# 5. (full only) Otterface on every unit of lib/ and bin/, with the command
#    dune ran. Each outerface goes through mockerface, and the unit must
#    compile against those mocks alone.
# 6. Otterface on libraries of lib/, given every command (alias module
#    included): three units of lib/sig (quick), or each library whole (full).
#    Each outerface goes through mockerface, and the library must build
#    against those mocks alone.
# 7. The same on a two-unit wrapped library over Path and Ident, whose
#    units need different parts of Path's recursive type group: Mock.merge
#    joins them.
#
# Outerfaces are checked with only Stdlib itself real: a Stdlib__X missing
# from the mocks must not be found in the standard library directory.
# Otterface compiles the candidates it rejects on an unbound name anyway, and
# stops if one passes (OTTERFACE_VERIFY_UNBOUND).
# Exits non-zero when a step does not give the expected outcome.
#
# Usage: otterface.sh MOCKERFACE OTTERFACE BUILD_ROOT CMDLINER quick|full
#   MOCKERFACE  the mockerface executable
#   OTTERFACE   the otterface executable
#   BUILD_ROOT  dune's build context (_build/default): compiled interfaces
#               and copies of the sources of lib/ and bin/
#   CMDLINER    the installed cmdliner.cma, whose directory holds its
#               interface
#   quick|full  steps 6 (three units) and 7, about five minutes; or steps
#               5, 6 (everything) and 7, about 80 minutes
# Run it with: opam exec -- dune build @selftest (quick) or @selftest-full
set -eu
export OTTERFACE_VERIFY_UNBOUND=1

# The current directory as the tools can read it: under Cygwin (Windows),
# with a drive letter, not as /cygdrive/d/...
if command -v cygpath > /dev/null 2>&1; then
  here() { cygpath -m "$(pwd)"; }
else
  here() { pwd; }
fi
abs() { echo "$(cd "$(dirname "$1")" && here)/$(basename "$1")"; }
mockerface=$(abs "$1")
otterface=$(abs "$2")
root=$(cd "$3" && here)
cmdliner=$(cd "$(dirname "$4")" && here)
scope=$5
case $scope in
  quick | full) ;;
  *)
    echo "otterface.sh: quick or full, not $scope"
    exit 2
    ;;
esac
stdlib=$(ocamlc -where | tr -d '\r')
cl=$stdlib/compiler-libs

work=$(cd "$(mktemp -d)" && here)
trap 'rm -rf "$work"' EXIT
cd "$work"

fail() {
  echo "FAILED: $*"
  exit 1
}

# Unit name to file base name, and back.
file_base() { printf '%s\n' "$1" | awk '{ print tolower(substr($0, 1, 1)) substr($0, 2) }'; }
capitalize() { printf '%s\n' "$1" | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }'; }

sig=lib/sig/.otterface_sig.objs/byte
mock=lib/mock/.mockerface.objs/byte
outer=lib/outer/.otterface_outer.objs/byte
# dune's flags (dune rules), for a unit and for an alias module.
warnings="-w @1..3@5..28@31..39@43@46..47@49..57@61..62@67@69-40"
flags="$warnings -strict-sequence -strict-formats -short-paths -keep-locs -g"
flags="$flags -bin-annot -bin-annot-occurrences -no-alias-deps -opaque"
alias_flags="-nopervasives -nostdlib $warnings -strict-sequence"
alias_flags="$alias_flags -strict-formats -short-paths -keep-locs -w -53 -w -49"
alias_flags="$alias_flags -g -bin-annot -bin-annot-occurrences -no-alias-deps"
alias_flags="$alias_flags -opaque"
# The flags a check compiles with: the output and debugging flags dropped.
check_flags="-strict-sequence -strict-formats -short-paths -no-alias-deps"
check_alias_flags="-nopervasives -nostdlib -w -49 $check_flags"
mkdir mlo real
cp "$stdlib/stdlib.cmi" "$stdlib/camlinternalFormatBasics.cmi" real/

# The unit of a source file: its library's prefix and its capitalized base
# name, or dune__exe__Main for an executable.
unit_of() { # prefix src
  case $1 in
    dune__exe__) echo dune__exe__Main ;;
    *) echo "$1$(capitalize "$(basename "$2" .ml)")" ;;
  esac
}

# dune's -cmi-file when the unit has an interface.
cmi_file() { # base obj unit src
  if [ -f "$1/${4%.ml}.mli" ]; then echo "-cmi-file $2/$3.cmi"; fi
}

# One unit: its source, object directory, alias module to open (or -), the
# prefix of its object files, then its -I directories.
outerface() { # src obj open prefix dir...
  src=$1 obj=$2 open=$3 prefix=$4
  shift 4
  incs=""
  for d in "$@"; do incs="$incs -I $d"; done
  if [ "$open" = - ]; then opens=""; else opens="-open $open"; fi
  base=$(basename "$src" .ml)
  unit=$(unit_of "$prefix" "$src")
  # Files named after the source: both executables' units are
  # dune__exe__Main.
  key=$(echo "$src" | tr / _)
  start=$(date +%s)
  (cd "$root" && "$otterface" -o "$work/mlo/$key.mlo" -- ocamlc $flags \
    -I "$obj" $incs $(cmi_file "$root" "$obj" "$unit" "$src") $opens \
    -o "$obj/$unit.cmo" -c -impl "$src") ||
    fail "step 5: otterface on $src"
  "$mockerface" "mlo/$key.mlo" -o "mocks-$key" 2> "mock-$key.err" ||
    { cat "mock-$key.err"; fail "step 5: mockerface on the outerface of $src"; }
  mkdir "out-$key"
  mli=$root/$(dirname "$src")/$base.mli
  if [ -f "$mli" ]; then
    ocamlc -c -nostdlib -nocwd $check_flags -I real -I "mocks-$key" $opens \
      -o "out-$key/$unit.cmi" "$mli" || fail "step 5: $mli against its mocks"
    cmi="-cmi-file out-$key/$unit.cmi"
  else
    cmi=""
  fi
  ocamlc -c -nostdlib -nocwd $check_flags -I real -I "mocks-$key" $opens $cmi \
    -o "out-$key/$unit.cmo" -impl "$root/$src" ||
    fail "step 5: $src against its mocks"
  echo "$src: $(grep -c '^module' "mlo/$key.mlo") modules," \
    "$(wc -l < "mlo/$key.mlo" | awk '{ print $1 }') lines, $(($(date +%s) - start)) s"
}

# A library under BASE: the commands of its alias module and of some of its
# units, as dune runs them. Its outerface goes through mockerface, and the
# library must build against those mocks alone: the alias module, then each
# unit in dependency order, each against the units before it.
library() { # step base alias-module obj prefix "sources" dir...
  step=$1 base=$2 open=$3 obj=$4 prefix=$5 srcs=$6
  shift 6
  incs=""
  for d in "$@"; do incs="$incs -I $d"; done
  lc=$(file_base "$open")
  dir=$(dirname "$(echo "$srcs" | awk '{ print $1 }')")
  set -- -- ocamlc $alias_flags -I "$obj" -o "$obj/$lc.cmo" -c \
    -impl "$dir/$lc.ml-gen"
  for src in $srcs; do
    unit=$(unit_of "$prefix" "$src")
    set -- "$@" -- ocamlc $flags -I "$obj" $incs \
      $(cmi_file "$base" "$obj" "$unit" "$src") -open "$open" \
      -o "$obj/$unit.cmo" -c -impl "$src"
  done
  start=$(date +%s)
  (cd "$base" && "$otterface" -o "$work/mlo/lib-$lc.mlo" "$@") ||
    fail "step $step: otterface on $open"
  "$mockerface" "mlo/lib-$lc.mlo" -o "mocks-$lc" 2> "mock-$lc.err" ||
    { cat "mock-$lc.err"; fail "step $step: mockerface on the outerface of $open"; }
  out=out-$lc
  mkdir "$out"
  strict="-nostdlib -I real -I mocks-$lc"
  ocamlc -c -nocwd $check_alias_flags $strict -o "$out/$lc.cmo" \
    -impl "$base/$dir/$lc.ml-gen" ||
    fail "step $step: $lc.ml-gen against its mocks"
  files=$(for src in $srcs; do
    b=$(basename "$src" .ml)
    echo "$b.ml"
    if [ -f "$base/$dir/$b.mli" ]; then echo "$b.mli"; fi
  done)
  for f in $(cd "$base/$dir" && ocamldep -sort $files | tr -d '\r'); do
    b=$(basename "$f" | sed 's/\.mli*$//')
    unit=$prefix$(capitalize "$b")
    case $f in
      *.mli) ocamlc -c -nocwd $check_flags $strict -I "$out" -open "$open" \
          -o "$out/$unit.cmi" "$base/$dir/$f" ||
          fail "step $step: $dir/$f against its mocks" ;;
      *)
        if [ -f "$base/$dir/$b.mli" ]; then cmi="-cmi-file $out/$unit.cmi"
        else cmi=""; fi
        ocamlc -c -nocwd $check_flags $strict -I "$out" -open "$open" $cmi \
          -o "$out/$unit.cmo" -impl "$base/$dir/$f" ||
          fail "step $step: $dir/$f against its mocks" ;;
    esac
  done
  echo "$open ($(echo $srcs | wc -w | awk '{ print $1 }') units): $(grep -c '^module' "mlo/lib-$lc.mlo") modules," \
    "$(wc -l < "mlo/lib-$lc.mlo" | awk '{ print $1 }') lines, $(($(date +%s) - start)) s"
}

if [ "$scope" = full ]; then
  echo "== 5. otterface on its own units, checked by mockerface"
  for f in "$root"/lib/sig/*.ml; do
    outerface "lib/sig/$(basename "$f")" $sig Otterface_sig otterface_sig__ \
      "$cl" "$stdlib/unix"
  done
  for f in "$root"/lib/mock/*.ml; do
    outerface "lib/mock/$(basename "$f")" $mock Mockerface mockerface__ \
      "$cl" $sig
  done
  for f in "$root"/lib/outer/*.ml; do
    outerface "lib/outer/$(basename "$f")" $outer Otterface_outer \
      otterface_outer__ "$cl" "$stdlib/unix" $sig
  done
  outerface bin/mockerface/main.ml bin/mockerface/.main.eobjs/byte - \
    dune__exe__ "$cmdliner" "$cl" "$stdlib/unix" $mock $sig
  outerface bin/otterface/main.ml bin/otterface/.main.eobjs/byte - \
    dune__exe__ "$cmdliner" "$cl" "$stdlib/unix" $outer $sig
fi

echo "== 6. otterface on its own libraries ($scope), checked by mockerface"
if [ "$scope" = quick ]; then
  library 6 "$root" Otterface_sig $sig otterface_sig__ \
    "lib/sig/ocamlc.ml lib/sig/deps.ml lib/sig/printer.ml" "$cl" "$stdlib/unix"
else
  library 6 "$root" Otterface_sig $sig otterface_sig__ \
    "$(cd "$root" && echo lib/sig/*.ml)" "$cl" "$stdlib/unix"
  library 6 "$root" Mockerface $mock mockerface__ \
    "$(cd "$root" && echo lib/mock/*.ml)" "$cl" $sig
  library 6 "$root" Otterface_outer $outer otterface_outer__ \
    "$(cd "$root" && echo lib/outer/*.ml)" "$cl" "$stdlib/unix" $sig
fi

echo "== 7. otterface on a library over Path and Ident, checked by mockerface"
# Pathname__Show uses Path.t abstractly; Pathname__Make builds one: their
# mocks of Path hold different parts of its recursive group (t, extra_ty).
mkdir -p p7/src/.objs
cd p7/src
cat > pathname.ml-gen <<'EOF'
module Make = Pathname__Make
module Show = Pathname__Show
EOF
cat > show.ml <<'EOF'
let show p = Path.name p ^ " in " ^ Ident.name (Path.head p)
EOF
cat > make.mli <<'EOF'
val local : string -> Path.t
val field : Path.t -> string -> Path.t
EOF
cat > make.ml <<'EOF'
let local s = Path.Pident (Ident.create_local s)
let field p s = Path.Pdot (p, s)
let () = assert (Show.show (field (local "m") "x") <> "")
EOF
ocamlc $alias_flags -I .objs -o .objs/pathname.cmo -c -impl pathname.ml-gen
ocamlc $flags -I .objs -I "$cl" -open Pathname -o .objs/pathname__Show.cmo \
  -c -impl show.ml
ocamlc $flags -I .objs -I "$cl" -open Pathname -o .objs/pathname__Make.cmi \
  -c -intf make.mli
ocamlc $flags -I .objs -I "$cl" -cmi-file .objs/pathname__Make.cmi \
  -open Pathname -o .objs/pathname__Make.cmo -c -impl make.ml
cd "$work"
library 7 "$work/p7" Pathname src/.objs pathname__ "src/show.ml src/make.ml" \
  "$cl"
cat mlo/lib-pathname.mlo
