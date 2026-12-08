# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision 53e3190dae697526727e29c48b6620c2200232da, 2026-12-07).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a System::CPU.count call, once the process has asked

Typical 0.098, interval 0.077 to 0.114, measure error 0.016, worst case 0.114 (revision 94ce33fda51c8ad683710f40874f4d1cf5af9bba, 2026-12-08).

### milliseconds to require the gem

Typical 19.46, interval 15.36 to 41.27, measure error 21.81, worst case 41.27 (revision 94ce33fda51c8ad683710f40874f4d1cf5af9bba, 2026-12-08).

### milliseconds to the first System::CPU.count answer

Typical 26.07, interval 21.23 to 70.63, measure error 44.56, worst case 70.63 (revision 94ce33fda51c8ad683710f40874f4d1cf5af9bba, 2026-12-08).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 82, interval 82 to 82, measure error 0, worst case 82 (revision 2308069acf1b535cc8d62808ada1ea737b38d440, 2026-12-08).
