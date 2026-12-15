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
#
# Exits non-zero when a step does not give the expected outcome.
#
# Usage: run.sh MOCKERFACE BUILD_ROOT
#   MOCKERFACE  the mockerface executable
#   BUILD_ROOT  dune's build context (_build/default): compiled interfaces
#               and copies of the sources of lib/ and bin/
# Run it with: opam exec -- dune build @selftest
set -eu

case $1 in /*) mockerface=$1 ;; *) mockerface=$(pwd)/$1 ;; esac
root=$(cd "$2" && pwd)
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
printf 'module Deps = Deps\nmodule Ocamlc = Ocamlc\nmodule Printer = Printer\nmodule Source = Source\n' \
  > src/otterface_sig.ml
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
