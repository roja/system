# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision b940a77fd589401ff3f736beb5596a4c4fa47550, 2026-12-11).

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision 0c93777d52143a573df4a7321b423caf86c700c0, 2026-12-11).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a call, once required

Typical 0.1, interval 0.08 to 0.101, measure error 0.001, worst case 0.101 (revision 0699f8d92a714768a58e1ace42afb86f252d59ef, 2026-12-11).

### milliseconds to require

Typical 11.52, interval 9.17 to 26.26, measure error 14.74, worst case 26.26 (revision 0699f8d92a714768a58e1ace42afb86f252d59ef, 2026-12-11).

### milliseconds to the first answer

Typical 19.3, interval 16.71 to 33.86, measure error 14.56, worst case 33.86 (revision 0699f8d92a714768a58e1ace42afb86f252d59ef, 2026-12-11).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 89, interval 89 to 89, measure error 0, worst case 89 (revision f025107b2ceffca37e08f403aca11dc721a6310d, 2026-12-10).

### KiB installed

Typical 98, interval 98 to 98, measure error 0, worst case 98 (revision 0c93777d52143a573df4a7321b423caf86c700c0, 2026-12-11).

### bytes the .gem is

Typical 32256, interval 32256 to 32256, measure error 0, worst case 32256 (revision 0c93777d52143a573df4a7321b423caf86c700c0, 2026-12-11).

### KiB installed

Typical 99, interval 99 to 99, measure error 0, worst case 99 (revision fbd798c0b35f62cdbce2d32c6a8b64b2e1e899b5, 2026-12-11).

### bytes the .gem is

Typical 32768, interval 32768 to 32768, measure error 0, worst case 32768 (revision fbd798c0b35f62cdbce2d32c6a8b64b2e1e899b5, 2026-12-11).
