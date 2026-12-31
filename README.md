# EE3201 HK261 - Extended Module: MAC + bo loc FIR (ban tham khao)

**Nguon goc:** RTL (`rtl/`), testbench (`tb/`) va script (`scripts/`, `run.sh`) do cong cu AI (Claude) viet.
Report va log do nhom chay Genus, Tempus, Xcelium tren server ngay 26-27/12/2026.
De yeu cau nhom tu viet RTL: hoi TA truoc khi nop bat ky phan nao cua ban nay.

| Thu muc | Noi dung |
|---|---|
| `rtl/` | `mac` (L=1), `mac_l3` (L=5, chua dat Level 3), `mac_l3b` (L=6, dat Level 3), `ext2_fir` |
| `tb/` | testbench cua MAC va cua bo loc |
| `constraints/` | `mac.sdc` (HVT 1.0 V, 2.500 ns), khung SDC, so do flip-flop 4 option |
| `scripts/`, `run.sh`, `config.sh` | toan bo luong; `bash run.sh all` chua duoc chay thu tron ven |
| `sim/` | log RTL, gate-level, FIR, sweep |
| `reports/syn`, `reports/sta` | 3 level, chu ky ngan nhat cua 4 option, Q9, FIR; so cua moi diem sweep o `summary.csv` |
| `doc/` | bao cao Word |

## Ket qua chinh (HVT 1.0 V)
| Level | RTL | T (ns) | Setup / hold (ns) | Gate-level |
|---|---|---|---|---|
| 1 | mac | 5.000 | 0.129 / 0.053 | PASSED 15267 |
| 2 | mac | 4.000 | 0.107 / 0.053 | PASSED 15267 |
| 3 | mac_l3b | 2.500 | 0.078 / 0.049 | PASSED 15522 |

## Cay thu muc
Giong thu muc `ee3201_TEAM_mac` tren server. Thu muc rong trong goi la vi noi dung chua lay ve:
- `netlist/`, moi file `.sdf`: chi giu tren server.
- `logs/`, `constraints/run/`, `reports/syn/ff_*`: file trung gian do `run.sh` tao lai.
- `reports/syn/` cua cac diem sweep giua chung: chi de tren server; so da co o `reports/summary.csv`.
- `reports/sta/` cua cac diem sweep giua chung: tren server cung rong.

Bo han: file thu vien/PDK, `fv/`, `sim/run_*`, `xcelium.d/` (rac cua cong cu).
`tb/ext2_vec/` la vector cua de (`ext2-files.tar`), khong phai cua nhom.

Tai lieu cua mon hoc la noi bo: khong dua goi nay len noi cong khai.
