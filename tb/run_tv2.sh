#!/bin/sh
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
evidence="$repo/doc/simulation/tv2"

for module in treble_eq gain_controller; do
    (
        cd "$repo"
        iverilog -g2012 -Wall -s "tb_$module" -o "$scratch/$module.vvp" \
            "rtl/treble_control/$module.sv" "tb/tb_$module.sv"
    )
    (
        cd "$scratch"
        vvp -N "./$module.vvp"
    ) > "$scratch/$module.log" 2>&1 || {
        cat "$scratch/$module.log"
        exit 1
    }
done

{
    printf 'TV2 SystemVerilog simulation\n'
    iverilog -V 2>/dev/null | sed -n '1p'
    printf 'Base commit: '
    git -C "$repo" rev-parse --short HEAD
    printf 'SHA-256 of compiled sources:\n'
    (
        cd "$repo"
        shasum -a 256 rtl/treble_control/treble_eq.sv rtl/treble_control/gain_controller.sv \
            tb/tb_treble_eq.sv tb/tb_gain_controller.sv
    )
    for module in treble_eq gain_controller; do
        printf '\n%s\n' "$module"
        cat "$scratch/$module.log"
    done
} > "$scratch/tv2_simulation.log"

mkdir -p "$evidence"
# Keep the original simulator traces as compressed VCD files for handoff.
for wave in tv2_treble tv2_gain; do
    gzip -n -c "$scratch/$wave.vcd" > "$evidence/$wave.vcd.gz"
done
cp "$scratch/treble_response.csv" "$scratch/tv2_simulation.log" "$evidence"
cat "$evidence/tv2_simulation.log"
