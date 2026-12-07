# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision 7d9bb412e6603685810df514befe695fa5ac51f0, 2026-12-07).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a System::CPU.count call, once the process has asked

Typical 0.08, interval 0.076 to 0.117, measure error 0.037, worst case 0.117 (revision 7d9bb412e6603685810df514befe695fa5ac51f0, 2026-12-07).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 84, interval 84 to 84, measure error 0, worst case 84 (revision 7d9bb412e6603685810df514befe695fa5ac51f0, 2026-12-07).
