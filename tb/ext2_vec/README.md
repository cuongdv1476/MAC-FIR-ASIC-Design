# Extension 2 kit (EE3201)

These files go with Version 1.0 of the specification.

Files for Section 6 of the specification. Every file is a list of 16-bit hex words, one per line, that
`$readmemh` reads directly; lines that start with `//` are comments.

| Folder | Coefficients `coef.mem` | Input `x.mem` | Expected output `y.mem` |
| --- | --- | --- | --- |
| `test/` | the test set, easy to recognise | 5051 samples | 5051 samples |
| `lpf/` | low-pass filter set | 5051 samples | 5051 samples |
| `hpf/` | high-pass filter set | 5051 samples | 5051 samples |
| `bpf/` | band-pass filter set | 5051 samples | 5051 samples |

- `coef.mem` holds h[0] to h[62] in Q1.15, in this order.
- Each `x.mem` has three parts: an impulse (63 samples), the worst-case block of that set with 63 zeros (126
  samples), and three tones with 48, 16 and 8 samples per period (4862 samples).
- `y.mem` is the expected output of the filter for that input, bit for bit.

`y.mem` follows the algorithm of Section 6.4 of the specification exactly, with its rounding and saturation. To check
inputs of your own, write a short model of that algorithm.
