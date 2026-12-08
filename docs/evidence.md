# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision 3e84061ffe968c493613019c092bb643e12b9909, 2026-12-08).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a call, once required

Typical 0.094, interval 0.077 to 0.138, measure error 0.044, worst case 0.138 (revision 94ece03f5b3e380733c151b61cb87c064506b2fb, 2026-12-08).

### milliseconds to require

Typical 24.51, interval 15.76 to 50.74, measure error 26.23, worst case 50.74 (revision 94ece03f5b3e380733c151b61cb87c064506b2fb, 2026-12-08).

### milliseconds to the first answer

Typical 31.79, interval 22.32 to 58.87, measure error 27.08, worst case 58.87 (revision 94ece03f5b3e380733c151b61cb87c064506b2fb, 2026-12-08).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 86, interval 86 to 86, measure error 0, worst case 86 (revision d96b8a3a4ed9e1298b03307965a68465ece0de5e, 2026-12-08).
