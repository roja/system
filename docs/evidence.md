# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision f727f63c2eb32f9179c8384ffe0442a9e76acec3, 2026-12-06).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a System::CPU.count call, once the process has asked

Typical 0.1, interval 0.084 to 0.108, measure error 0.008, worst case 0.108 (revision f727f63c2eb32f9179c8384ffe0442a9e76acec3, 2026-12-06).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 73, interval 73 to 73, measure error 0, worst case 73 (revision f727f63c2eb32f9179c8384ffe0442a9e76acec3, 2026-12-06).
