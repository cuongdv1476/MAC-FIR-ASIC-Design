#!/usr/bin/env python3
"""Tone part of the filter: input next to output for the three filter sets.

Usage: python3 scripts/ext2_plot.py [folder of ext2_out_*.txt] [picture]
Needs matplotlib, so run it on your own computer if the server has none.
"""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

folder = sys.argv[1] if len(sys.argv) > 1 else "sim/run_ext2"
picture = sys.argv[2] if len(sys.argv) > 2 else "ext2_tones.png"
SETS = [("lpf", "low-pass", 48), ("bpf", "band-pass", 16), ("hpf", "high-pass", 8)]

fig, axes = plt.subplots(3, 1, figsize=(9, 7), sharex=True)
for ax, (name, title, tone) in zip(axes, SETS):
    rows = [tuple(map(int, line.split())) for line in open(f"{folder}/ext2_out_{name}.txt")]
    n, x, y = zip(*rows[-96:])                       # settled part of the tones
    ax.plot(n, [v / 32768 for v in x], color="0.65", label="input x")
    ax.plot(n, [v / 32768 for v in y], color="#1f5fa8", lw=2, label="output y")
    ax.set_title(f"{title}: keeps the tone with {tone} samples per period", fontsize=10)
    ax.set_ylabel("Q1.15")
    ax.grid(alpha=0.3)
axes[0].legend(loc="upper right", ncol=2)
axes[-1].set_xlabel("sample index n")
fig.tight_layout()
fig.savefig(picture, dpi=150)
print("wrote", picture)
