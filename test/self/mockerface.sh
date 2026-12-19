#!/bin/sh
# Mockerface on its own tools and on their dependencies, part of runtest.
#
# 1. Mock (with --stubs) the compiled interfaces of the tools' own modules:
#    mockerface's (lib/sig, lib/mock, bin/mockerface), then otterface's
#    (lib/outer, bin/otterface).
# 2. Mock (with --stubs), in one run, every unit of compiler-libs.common and
#    unix, closed under the interfaces they import; the values with no dummy
#    are counted by module. Then cmdliner, on its own.
# 2b. Print those mocks again (level 1): the text is the same.
# 2c. Each of those mocks and its real interface include each other
#    (test/faithful).
# 2d. Hooks of those interfaces compile; the items with no hook are counted
#    by reason.
# 3. Type-check the tools' own sources against those mocks only, with the
#    real libraries off the load path: the mocks are faithful in what the
#    tools use.
# 4. Link each tool against the stubs of all its dependencies: it links, and
#    stops at startup on the first value with no dummy (values of abstract
#    types owned by another unit, such as Ident.Set.empty).
# 4b. Link each tool against the real compiler-libs and stubs of cmdliner and
#    unix: it starts, and stops at its first call to a stub.
#
# Prints only what does not depend on cmdliner's version or on the machine:
# test/self/dune compares it with mockerface.expected. Exits non-zero, with
# the reason on stderr, when a step does not give the expected outcome.
#
# Usage: mockerface.sh MOCKERFACE FAITHFUL BUILD_ROOT OCAMLCOMMON UNIX CMDLINER
#   MOCKERFACE   the mockerface executable
#   FAITHFUL     the test/faithful executable
#   BUILD_ROOT   dune's build context (_build/default): compiled interfaces
#                and copies of the sources of lib/ and bin/
#   OCAMLCOMMON  ocamlcommon.cma, UNIX unix.cma, CMDLINER cmdliner.cma: the
#                installed libraries, whose directories hold their interfaces
set -eu

# The current directory as the tools can read it: under Cygwin (Windows),
# with a drive letter, not as /cygdrive/d/...
if command -v cygpath > /dev/null 2>&1; then
  here() { cygpath -m "$(pwd)"; }
else
  here() { pwd; }
fi
abs() { echo "$(cd "$(dirname "$1")" && here)/$(basename "$1")"; }
mockerface=$(abs "$1")
faithful=$(abs "$2")
root=$(cd "$3" && here)
cl=$(cd "$(dirname "$4")" && here)
unix=$(cd "$(dirname "$5")" && here)
cmdliner=$(cd "$(dirname "$6")" && here)
ocamlcommon=$cl/$(basename "$4")
unix_cma=$unix/$(basename "$5")
cmdliner_cma=$cmdliner/$(basename "$6")

work=$(cd "$(mktemp -d)" && here)
trap 'rm -rf "$work"' EXIT
cd "$work"

fail() {
  echo "FAILED: $*" >&2
  exit 1
}

# The number of lines of standard input, unpadded (BSD wc pads it).
lines() { wc -l | awk '{ print $1 }'; }

# Each distinct line of standard input with its count, in GNU uniq -c's
# format, which BSD uniq -c pads differently.
count_lines() {
  sort | uniq -c | awk '{ n = $1; sub(/^ *[0-9]+ /, ""); printf "%7d %s\n", n, $0 }'
}

# A native Windows tool ends its lines with CRLF; a Cygwin shell keeps the
# CR. Its output, without it.
nocr() { tr -d '\r'; }

# Unit name to file base name: lowercase the first letter.
file_base() { printf '%s\n' "$1" | awk '{ print tolower(substr($0, 1, 1)) substr($0, 2) }'; }

# The compilation units of a library archive, as .cmi files in its directory.
units() { # archive
  ocamlobjinfo "$1" | nocr | awk '/^Unit name: / { print $3 }' |
    while read -r unit; do
      cmi=$(dirname "$1")/$(file_base "$unit").cmi
      if [ -f "$cmi" ]; then echo "$cmi"; fi
    done
}

# The interfaces a .cmi imports.
imports() {
  ocamlobjinfo "$1" | nocr |
    awk '/^Interfaces imported/ { on = 1; next } /^[^ \t]/ { on = 0 } on { print $2 }'
}

# Stubs of some interfaces in a directory; their warnings in DIR.warnings.
stubs() { # dir mockerface-argument...
  dir=$1
  shift
  "$mockerface" --stubs "$@" -o "$dir" 2> "$dir.warnings" ||
    { cat "$dir.warnings" >&2; fail "mockerface --stubs into $dir"; }
}

sig=$root/lib/sig/.otterface_sig.objs/byte
mock=$root/lib/mock/.mockerface.objs/byte
outer=$root/lib/outer/.otterface_outer.objs/byte

echo "== 1. mockerface on the tools' own interfaces"
own() { # name dir... (the stubs go to own-NAME)
  name=$1
  shift
  cmis=$(for d in "$@"; do ls "$d"/*.cmi; done)
  n_cmis=$(echo "$cmis" | lines)
  stubs "own-$name" -I "$cl" -I "$cmdliner" -I "$unix" -I "$sig" $cmis
  n=$(ls "own-$name"/*.cmo | lines)
  [ "$n" -eq "$n_cmis" ] || fail "step 1: $n stubs of $n_cmis $name interfaces"
  echo "$name: $n_cmis interfaces, stubs compiled"
  cat "own-$name.warnings"
}
own mockerface "$sig" "$mock" "$root/bin/mockerface/.main.eobjs/byte"
own otterface "$outer" "$root/bin/otterface/.main.eobjs/byte"

echo "== 2. mockerface on the dependencies"
dirs="$cl $unix"
deps=$( (units "$ocamlcommon"
  units "$unix_cma") | sort -u)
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
n_deps=$(echo "$deps" | lines)
stubs deps $deps
n=$(ls deps/*.cmo | lines)
[ "$n" -eq "$n_deps" ] || fail "step 2: $n stubs of $n_deps interfaces"
echo "compiler-libs.common and unix, closed: $n_deps interfaces, stubs compiled"
echo "values with no dummy: $(grep -c warning deps.warnings || true), by module:"
sed -n 's/^mockerface: warning: no value for \([^.]*\)\..*/\1/p' deps.warnings |
  count_lines
cmdliner_cmis=$(units "$cmdliner_cma")
stubs cmdliner $cmdliner_cmis
[ "$(ls cmdliner/*.cmo | lines)" -eq "$(echo "$cmdliner_cmis" | lines)" ] ||
  fail "step 2: stubs of cmdliner"
echo "cmdliner: stubs compiled"

echo "== 2b. the mocks print again to the same text"
"$mockerface" deps/*.cmi -o reprint 2> reprint.warnings ||
  { cat reprint.warnings >&2; fail "step 2b: mockerface on the mocks"; }
for f in deps/*.mli; do
  cmp -s "$f" "reprint/$(basename "$f")" || fail "step 2b: $f prints differently"
done
echo "$n_deps interfaces print identically"

echo "== 2c. the mocks and their real interfaces include each other"
"$faithful" -I "$cl" -I "$unix" deps/*.cmi > faithful.out ||
  { cat faithful.out >&2; fail "step 2c"; }
"$faithful" -I "$cmdliner" cmdliner/*.cmi > faithful.out ||
  { cat faithful.out >&2; fail "step 2c: cmdliner"; }
echo "$n_deps interfaces, and cmdliner's, equivalent to their mocks"

echo "== 2d. hooks of the dependencies"
hooks() { # dir mockerface-argument...
  dir=$1
  shift
  "$mockerface" --hooks "$@" -o "$dir" 2> "$dir.warnings" ||
    { cat "$dir.warnings" >&2; fail "mockerface --hooks into $dir"; }
}
hooks hooks $deps
n=$(ls hooks/mockerface_hooks__*.cmo | lines)
[ "$n" -eq "$n_deps" ] || fail "step 2d: $n hook modules of $n_deps interfaces"
echo "compiler-libs.common and unix: $n_deps interfaces, hooks compiled"
echo "items with no hook: $(grep -c 'no hook for' hooks.warnings || true), by reason:"
sed -n 's/^mockerface: warning: no hook for .* (\([^()]*\)); it .*/\1/p' hooks.warnings |
  sed 's/^\([^ ]*\) is applied to a functor.*/a module applied to a functor/' |
  count_lines
hooks hooks-cmdliner $cmdliner_cmis
echo "cmdliner: hooks compiled"

echo "== 3. the tools' sources type-check against the mocks only"
# The sources unwrapped, each library with the alias module dune generates
# for it, and each tool's main.ml in a directory of its own.
mkdir sources
libs="otterface_sig:lib/sig mockerface:lib/mock otterface_outer:lib/outer"
for l in $libs; do
  for f in "$root/${l#*:}"/*.ml; do
    m=$(basename "$f" .ml | awk '{ print toupper(substr($0,1,1)) substr($0,2) }')
    echo "module $m = $m"
  done > "sources/${l%%:*}.ml"
  cp "$root/${l#*:}"/*.ml "$root/${l#*:}"/*.mli sources/
done
order=$(cd sources && ocamldep -sort -I . *.mli *.ml | nocr)
# Compile them in DIR against the -I directories given, and make an archive
# of each library, which only links the units used, as dune links libraries.
compile() { # dir -I...
  dir=$1
  shift
  cp -r sources "$dir"
  (cd "$dir" && for f in $order; do
    ocamlc -c -nocwd -I . "$@" -w -a "$f" || fail "$dir: $f"
  done
  for l in $libs; do
    names="$(cd "$root/${l#*:}" && echo *.ml) ${l%%:*}.ml"
    ocamlc -a -o "${l%%:*}.cma" $(for f in $order; do
      # (*...): bash 3.2, macOS's sh, cannot parse an unbalanced ) here.
      case " $names " in (*" $f "*) echo "${f%.ml}.cmo" ;; esac
    done)
  done
  for t in mockerface otterface; do
    mkdir "$t"
    cp "$root/bin/$t/main.ml" "$t/"
    (cd "$t" && ocamlc -c -nocwd -I .. "$@" -w -a main.ml) ||
      fail "$dir: bin/$t/main.ml"
  done) || exit 1
}
# Link TOOL compiled in DIR, after the archives given.
link() { # output dir tool archive...
  out=$1 dir=$2 tool=$3
  shift 3
  case $tool in
    mockerface) libs_of_tool="otterface_sig mockerface" ;;
    otterface) libs_of_tool="otterface_sig otterface_outer" ;;
  esac
  ocamlc -o "$out" "$@" $(for l in $libs_of_tool; do echo "$dir/$l.cma"; done) \
    "$dir/$tool/main.cmo" || fail "linking $out"
}
compile typed -I "$work/deps" -I "$work/cmdliner"
echo "type-checked: $(($(echo $order | wc -w) + 2)) files"

echo "== 4. the tools linked against the stubs of all their dependencies"
deps_order=$(cd deps && ocamldep -sort -I . *.ml | nocr | tr ' ' '\n' |
  sed -n 's/\.ml$/.cmo/p')
(cd deps && ocamlc -a -o ../deps.cma $deps_order ../cmdliner/*.cmo)
for t in mockerface otterface; do
  link "$t-stubs.byte" typed $t deps.cma
  # The location names deps\ident.ml on Windows.
  out=$(./"$t-stubs.byte" --help 2>&1 | head -1 | nocr | tr '\\' / || true)
  case $out in
    *"Assertion failed"*) ;;
    *) fail "step 4: $t does not stop at a stub: $out" ;;
  esac
  echo "$t: links; it stops at the first value with no dummy: $out"
done

echo "== 4b. the tools on the real compiler-libs, stubs of cmdliner and unix"
stubs cli $(echo "$deps" | grep "^$unix/") $cmdliner_cmis
cli_order=$(cd cli && ocamldep -sort -I . *.ml | nocr | tr ' ' '\n' |
  sed -n 's/\.ml$/.cmo/p')
(cd cli && ocamlc -a -o ../cli.cma $cli_order)
compile real-cl -I "$work/cli" -I "$cl"
for t in mockerface otterface; do
  link "$t-cli.byte" real-cl $t -I "$cl" "$ocamlcommon" cli.cma
  out=$(./"$t-cli.byte" --help 2>&1 | head -1 || true)
  case $out in
    *cli[/\\]cmdliner.ml*"Assertion failed"*) ;;
    *) fail "step 4b: $t does not stop at a stub of Cmdliner: $out" ;;
  esac
  echo "$t: links and starts; it stops at its first call to a stub of Cmdliner"
done
