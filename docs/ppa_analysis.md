# PPA Analysis (Power, Performance, Area)

In VLSI design, PPA is the holy grail metric by which all chips are judged. You can always make a chip faster, but it will cost more power and area. You can make it smaller, but it might run slower.

## What is PPA?
* **Performance:** Typically measured by the Maximum Clock Frequency ($F_{max}$) or throughput (MACs per second).
* **Power:** Measured in milliwatts (mW). Broken down into Dynamic Power (switching activity) and Leakage Power (static drain).
* **Area:** Measured in square micrometers ($\mu m^2$) or gate count.

## PPA Reports

When Yosys, OpenSTA, and OpenROAD finish running, they write summary area, timing, power, and DRC reports under `reports/`.
