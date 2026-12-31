# EE3201 MAC - choices of the team. Every script reads this file.

TEAM=TEAM                 # your team id, also in the name of this folder

# --- lab server: check these names with "module avail"
MOD_GENUS=cadence/genus/211
MOD_TEMPUS=cadence/ssv231/231         # name used by the course scripts
MOD_XCELIUM=cadence/xcelium/2409       # name used by the course scripts

# --- sweep of the direct MAC on each option: "shortest longest" period to start
#     from, in ns. The longest must meet setup in Genus, the shortest must fail.
SWEEP_hvt1v0="3.500 5.000"
SWEEP_hvt1v2="1.500 2.400"
SWEEP_lvt1v0="1.300 2.200"
SWEEP_lvt1v2="0.900 1.500"

# --- target periods in ns, rounded down so that the frequency is really reached
#               Level 1   Level 2   Level 3
#     hvt1v0    5.000     4.000     2.500
#     hvt1v2    2.222     2.000     1.176
#     lvt1v0    2.000     1.739     1.052
#     lvt1v2    1.379     1.176     0.689

# --- after the option study: the option you choose, then the level you claim
CHOSEN_OPT=hvt1v0   # lowest energy per operation
CHOSEN_L2_T=4.000         # Level 2 target of that option (ns)
CHOSEN_L3_T=2.500         # Level 3 target of that option (ns)
SWEEP_L3="1.900 2.500"   # sweep of mac_l3b on that option
CLAIM_OPT=hvt1v0          # Level 1 is always claimed on hvt1v0
CLAIM_VER=mac_l3b   # mac (L=1), mac_l3 (L=5) or mac_l3b (L=6)
CLAIM_T=2.500   # target period of the level, in ns
