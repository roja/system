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

Typical 0.122, interval 0.079 to 0.18, measure error 0.058, worst case 0.18 (revision 0c81cd7cbff1a3ed5b7dde5f95fd509877c4313a, 2026-12-08).

### milliseconds to require

Typical 18.82, interval 15.4 to 66.64, measure error 47.82, worst case 66.64 (revision 0c81cd7cbff1a3ed5b7dde5f95fd509877c4313a, 2026-12-08).

### milliseconds to the first answer

Typical 25.18, interval 21.76 to 73.28, measure error 48.1, worst case 73.28 (revision 0c81cd7cbff1a3ed5b7dde5f95fd509877c4313a, 2026-12-08).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 85, interval 85 to 85, measure error 0, worst case 85 (revision df4aee033e468453945138b5c7c30877ca62a619, 2026-12-09).
