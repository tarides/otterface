#!/bin/sh
# Mockerface on itself and on its dependencies.
#
# 1. Mock (with --stubs) the compiled interfaces of mockerface's own modules.
# 2. Mock (with --stubs), in one run, every unit of its dependencies:
#    compiler-libs.common, cmdliner and unix, closed under the interfaces
#    they import.
# 3. Type-check mockerface's own sources against those mocks only, with the
#    real libraries off the load path: the mocks must be faithful.
# 4. Link mockerface against the stubs of all its dependencies: it links,
#    and stops at startup on the first value with no dummy (values of
#    abstract types owned by another unit, such as Ident.Set.empty).
# 4b. Link it against the real compiler-libs and stubs of cmdliner and unix:
#    it starts, and stops at its first call to a stub.
# 5. Otterface on units of lib/ and bin/, compiled as dune does: three units
#    of lib/sig (quick), or every unit (full). Each outerface goes through
#    mockerface, and the unit must compile against those mocks alone.
# 6. Otterface on libraries of lib/, given every command (alias module
#    included): three units of lib/sig (quick), or each library whole (full).
#    Each outerface goes through mockerface, and the library must build
#    against those mocks alone.
#
# Exits non-zero when a step does not give the expected outcome.
#
# Usage: run.sh MOCKERFACE OTTERFACE BUILD_ROOT quick|full
#   MOCKERFACE  the mockerface executable
#   OTTERFACE   the otterface executable
#   BUILD_ROOT  dune's build context (_build/default): compiled interfaces
#               and copies of the sources of lib/ and bin/
#   quick|full  how many units steps 5 and 6 cover (about five minutes, or
#               about 45 minutes)
# Run it with: opam exec -- dune build @selftest (quick) or @selftest-full
set -eu

case $1 in /*) mockerface=$1 ;; *) mockerface=$(pwd)/$1 ;; esac
case $2 in /*) otterface=$2 ;; *) otterface=$(pwd)/$2 ;; esac
root=$(cd "$3" && pwd)
scope=$4
case $scope in
  quick | full) ;;
  *)
    echo "run.sh: quick or full, not $scope"
    exit 2
    ;;
esac
stdlib=$(ocamlc -where)
lib=$(dirname "$stdlib")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

fail() {
  echo "FAILED: $*"
  exit 1
}

# Unit name to file base name: lowercase the first letter.
file_base() { printf '%s\n' "$1" | awk '{ print tolower(substr($0, 1, 1)) substr($0, 2) }'; }

# The compilation units of a library archive, as .cmi files in its directory.
units() { # archive dir
  ocamlobjinfo "$1" | awk '/^Unit name: / { print $3 }' |
    while read -r unit; do
      cmi=$2/$(file_base "$unit").cmi
      if [ -f "$cmi" ]; then echo "$cmi"; fi
    done
}

# The interfaces a .cmi imports.
imports() {
  ocamlobjinfo "$1" |
    awk '/^Interfaces imported/ { on = 1; next } /^[^ \t]/ { on = 0 } on { print $2 }'
}

echo "== 1. mockerface on its own interfaces"
own=$(ls "$root"/lib/sig/.otterface_sig.objs/byte/*.cmi \
  "$root"/lib/mock/.mockerface.objs/byte/*.cmi \
  "$root"/bin/mockerface/.main.eobjs/byte/*.cmi)
n_own=$(echo "$own" | wc -l)
"$mockerface" --stubs -I "$stdlib/compiler-libs" -I "$lib/cmdliner" \
  -I "$stdlib/unix" $own -o own 2> own.warnings ||
  { cat own.warnings; fail "step 1"; }
n=$(ls own/*.cmo | wc -l)
echo "$n_own interfaces, stubs compiled: $n"
[ "$n" -eq "$n_own" ] || fail "step 1"
cat own.warnings

echo "== 2. mockerface on its dependencies"
dirs="$stdlib/compiler-libs $lib/cmdliner $stdlib/unix"
deps=$( (units "$stdlib/compiler-libs/ocamlcommon.cma" "$stdlib/compiler-libs"
  units "$lib/cmdliner/cmdliner.cma" "$lib/cmdliner"
  units "$stdlib/unix/unix.cma" "$stdlib/unix") | sort -u)
while :; do
  more=$(for cmi in $deps; do imports "$cmi"; done | sort -u |
    while read -r unit; do
      base=$(file_base "$unit")
      for d in $dirs; do
        if [ -f "$d/$base.cmi" ]; then echo "$d/$base.cmi"; fi
      done
    done)
  next=$(printf '%s\n%s\n' "$deps" "$more" | sort -u)
  [ "$next" = "$deps" ] && break
  deps=$next
done
n_deps=$(echo "$deps" | wc -l)
"$mockerface" --stubs $deps -o deps 2> deps.warnings ||
  { cat deps.warnings; fail "step 2"; }
n=$(ls deps/*.cmo | wc -l)
echo "$n_deps interfaces, stubs compiled: $n"
[ "$n" -eq "$n_deps" ] || fail "step 2"
echo "values with no dummy: $(grep -c warning deps.warnings || true)," \
  "in $(sed -n 's/^mockerface: warning: no value for \([^.]*\)\..*/\1/p' \
    deps.warnings | sort -u | wc -l) modules"

echo "== 3. mockerface's sources type-check against the mocks only"
mkdir src
cp "$root"/lib/sig/*.ml "$root"/lib/sig/*.mli "$root"/lib/mock/*.ml \
  "$root"/lib/mock/*.mli "$root"/bin/mockerface/main.ml src/
# The alias modules dune generates for the two wrapped libraries.
for m in Deps Mockdir Ocamlc Printer Source; do
  echo "module $m = $m"
done > src/otterface_sig.ml
printf 'module Dummy = Dummy\nmodule Stubs = Stubs\n' > src/mockerface.ml
cd src
order=$(ocamldep -sort -I . *.mli *.ml)
for f in $order; do
  ocamlc -c -nocwd -I . -I ../deps -w -a "$f" || fail "step 3: $f"
done
echo "type-checked: $(echo $order | wc -w) files"
cd ..

echo "== 4. mockerface linked against the stubs of all its dependencies"
deps_order=$(cd deps && ocamldep -sort -I . *.ml | tr ' ' '\n' |
  sed -n 's/\.ml$/.cmo/p')
src_order=$(echo $order | tr ' ' '\n' | sed -n 's/\.ml$/.cmo/p')
# An archive, so that only the units mockerface uses are linked.
(cd deps && ocamlc -a -o ../deps.cma $deps_order)
ocamlc -o all-stubs.byte deps.cma $(for f in $src_order; do echo src/$f; done)
out=$(./all-stubs.byte --help 2>&1 | head -1 || true)
echo "linked; it stops at the first value with no dummy: $out"
case $out in *"Assertion failed"*) ;; *) fail "step 4" ;; esac

echo "== 4b. mockerface on the real compiler-libs, stubs of cmdliner and unix"
cli=$(echo "$deps" | grep -e /cmdliner/ -e /unix/)
"$mockerface" --stubs $cli -o cli 2> cli.warnings ||
  { cat cli.warnings; fail "step 4b"; }
mkdir src-cli
cp src/*.ml src/*.mli src-cli/
cd src-cli
for f in $order; do
  ocamlc -c -nocwd -I . -I ../cli -I +compiler-libs -w -a "$f" ||
    fail "step 4b: $f"
done
cli_order=$(cd ../cli && ocamldep -sort -I . *.ml | tr ' ' '\n' |
  sed -n 's/\.ml$/.cmo/p')
(cd ../cli && ocamlc -a -o ../cli.cma $cli_order)
ocamlc -I +compiler-libs -o ../cli-stubs.byte ocamlcommon.cma ../cli.cma \
  $src_order
cd ..
out=$(./cli-stubs.byte --help 2>&1 | head -1 || true)
echo "linked; it starts and stops at its first call to a stub: $out"
case $out in *cli/cmdliner.ml*"Assertion failed"*) ;; *) fail "step 4b" ;; esac

echo "== 5. otterface on its own units ($scope), checked by mockerface"
sig=lib/sig/.otterface_sig.objs/byte
mock=lib/mock/.mockerface.objs/byte
outer=lib/outer/.otterface_outer.objs/byte
cl="$stdlib/compiler-libs"
flags="-strict-sequence -strict-formats -short-paths -no-alias-deps"
mkdir mlo
# Outerfaces are checked with only Stdlib itself real: a Stdlib__X missing
# from the mocks must not be found in the standard library directory.
mkdir real
cp "$stdlib/stdlib.cmi" "$stdlib/camlinternalFormatBasics.cmi" real/
# One unit: its source, object directory, alias module to open (or -), the
# prefix of its object files, then its -I directories.
outerface() { # src obj open prefix dir...
  src=$1 obj=$2 open=$3 prefix=$4
  shift 4
  incs=""
  for d in "$@"; do incs="$incs -I $d"; done
  if [ "$open" = - ]; then opens=""; else opens="-open $open"; fi
  base=$(basename "$src" .ml)
  case $prefix in
    dune__exe__) unit=dune__exe__Main ;;
    *)
      cap=$(echo "$base" | awk '{ print toupper(substr($0,1,1)) substr($0,2) }')
      unit=$prefix$cap
      ;;
  esac
  # Files named after the source: both executables' units are
  # dune__exe__Main.
  key=$(echo "$src" | tr / _)
  start=$(date +%s)
  (cd "$root" && "$otterface" -o "$work/mlo/$key.mlo" -- ocamlc $flags \
    -I "$obj" $incs $opens -o "$obj/$unit.cmo" -c -impl "$src") ||
    fail "step 5: otterface on $src"
  "$mockerface" "mlo/$key.mlo" -o "mocks-$key" 2> "mock-$key.err" ||
    { cat "mock-$key.err"; fail "step 5: mockerface on the outerface of $src"; }
  mkdir "out-$key"
  mli=$root/$(dirname "$src")/$base.mli
  if [ -f "$mli" ]; then
    ocamlc -c -nostdlib -nocwd $flags -I real -I "mocks-$key" $opens \
      -o "out-$key/$unit.cmi" "$mli" || fail "step 5: $mli against its mocks"
    cmi="-cmi-file out-$key/$unit.cmi"
  else
    cmi=""
  fi
  ocamlc -c -nostdlib -nocwd $flags -I real -I "mocks-$key" $opens $cmi \
    -o "out-$key/$unit.cmo" -impl "$root/$src" ||
    fail "step 5: $src against its mocks"
  echo "$src: $(grep -c '^module' "mlo/$key.mlo") modules," \
    "$(wc -l < "mlo/$key.mlo") lines, $(($(date +%s) - start)) s"
}
if [ "$scope" = quick ]; then
  for f in ocamlc deps printer; do
    outerface "lib/sig/$f.ml" $sig Otterface_sig otterface_sig__ \
      "$cl" "$stdlib/unix"
  done
else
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
    dune__exe__ "$lib/cmdliner" "$cl" "$stdlib/unix" $mock $sig
  outerface bin/otterface/main.ml bin/otterface/.main.eobjs/byte - \
    dune__exe__ "$lib/cmdliner" "$cl" "$stdlib/unix" $outer $sig
fi

echo "== 6. otterface on its own libraries ($scope), checked by mockerface"
# A library: the commands of its alias module and of some of its units, as
# dune runs them. Its outerface goes through mockerface, and the library
# must build against those mocks alone: the alias module, then each unit in
# dependency order, each against the units before it.
library() { # alias-module obj prefix "sources" dir...
  open=$1 obj=$2 prefix=$3 srcs=$4
  shift 4
  incs=""
  for d in "$@"; do incs="$incs -I $d"; done
  lc=$(file_base "$open")
  dir=$(dirname "$(echo "$srcs" | awk '{ print $1 }')")
  alias_flags="-nopervasives -nostdlib -w -49 $flags"
  set -- -- ocamlc $alias_flags -I "$obj" -o "$obj/$lc.cmo" -c \
    -impl "$dir/$lc.ml-gen"
  for src in $srcs; do
    base=$(basename "$src" .ml)
    unit=$prefix$(echo "$base" | awk '{ print toupper(substr($0,1,1)) substr($0,2) }')
    set -- "$@" -- ocamlc $flags -I "$obj" $incs -open "$open" \
      -o "$obj/$unit.cmo" -c -impl "$src"
  done
  start=$(date +%s)
  (cd "$root" && "$otterface" -o "$work/mlo/lib-$lc.mlo" "$@") ||
    fail "step 6: otterface on $open"
  "$mockerface" "mlo/lib-$lc.mlo" -o "mocks-$lc" 2> "mock-$lc.err" ||
    { cat "mock-$lc.err"; fail "step 6: mockerface on the outerface of $open"; }
  out=out-$lc
  mkdir "$out"
  strict="-nostdlib -I real -I mocks-$lc"
  ocamlc -c -nocwd $alias_flags $strict -o "$out/$lc.cmo" \
    -impl "$root/$dir/$lc.ml-gen" || fail "step 6: $lc.ml-gen against its mocks"
  files=$(for src in $srcs; do
    base=$(basename "$src" .ml)
    echo "$base.ml"
    if [ -f "$root/$dir/$base.mli" ]; then echo "$base.mli"; fi
  done)
  for f in $(cd "$root/$dir" && ocamldep -sort $files); do
    base=$(basename "$f" | sed 's/\.mli*$//')
    unit=$prefix$(echo "$base" | awk '{ print toupper(substr($0,1,1)) substr($0,2) }')
    case $f in
      *.mli) ocamlc -c -nocwd $flags $strict -I "$out" -open "$open" \
          -o "$out/$unit.cmi" "$root/$dir/$f" ||
          fail "step 6: $dir/$f against its mocks" ;;
      *)
        if [ -f "$root/$dir/$base.mli" ]; then cmi="-cmi-file $out/$unit.cmi"
        else cmi=""; fi
        ocamlc -c -nocwd $flags $strict -I "$out" -open "$open" $cmi \
          -o "$out/$unit.cmo" -impl "$root/$dir/$f" ||
          fail "step 6: $dir/$f against its mocks" ;;
    esac
  done
  echo "$open ($(echo $srcs | wc -w) units): $(grep -c '^module' "mlo/lib-$lc.mlo") modules," \
    "$(wc -l < "mlo/lib-$lc.mlo") lines, $(($(date +%s) - start)) s"
}
if [ "$scope" = quick ]; then
  library Otterface_sig $sig otterface_sig__ \
    "lib/sig/ocamlc.ml lib/sig/deps.ml lib/sig/printer.ml" "$cl" "$stdlib/unix"
  exit 0
fi
library Otterface_sig $sig otterface_sig__ \
  "$(cd "$root" && echo lib/sig/*.ml)" "$cl" "$stdlib/unix"
library Mockerface $mock mockerface__ \
  "$(cd "$root" && echo lib/mock/*.ml)" "$cl" $sig
library Otterface_outer $outer otterface_outer__ \
  "$(cd "$root" && echo lib/outer/*.ml)" "$cl" "$stdlib/unix" $sig
