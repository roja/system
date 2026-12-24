# Evidence

The readings behind each headline claim: the typical value, its interval, the measure's error against its reference, and the worst case across the runs. Every figure carries the revision and date it was taken at.

## correct on the matrix

the right answer on every supported OS and Ruby

Measure: percent of the CI matrix cells where every fact equals the platform's own tool. Compared against: `nproc --all`, `sysctl -n hw.ncpu` and PowerShell's WMI query on the same runner.

Population: the three supported systems, 15 of 15 cells, which is `ubuntu-latest`, `macos-latest` and `windows-latest` on Ruby 3.1 to 4.0. Left out of that count, and why: the FreeBSD job, which runs the same suite on a fourth system and is evidence for the code rather than a cell in this figure; the Alpine and container jobs, which are Linux and so counted once already; the MRuby pair, whose comparison is a different measure; the `locale` job, which runs the same cell again under a comma-decimal locale and a bare one; `JRuby` on Linux and `JRuby on macOS`, which run it on an interpreter the matrix does not name; `Ruby head` and `JRuby on Windows`, which may fail without reddening a run and so are evidence for nothing; and `An x64 Ruby on Windows on Arm`, which may fail the same way, and runs the suite under an interpreter built for another processor than the machine's.

### percent of the matrix cells

Typical 100, interval 100 to 100, measure error 0, worst case 100 (revision 812ee6f77035992f203dd50e23f0665cd078a868, 2026-12-20).

## cheap calls

cheap enough to call anywhere

Measure: microseconds a `System::CPU.count` call costs once the process has asked, with the require and first-answer times beside it. Compared against: `Etc.nprocessors`, `sys-cpu`, `facter` and `ohai` on the same host.

### microseconds a call, once required

Typical 0.1, interval 0.077 to 0.156, measure error 0.056, worst case 0.156 (revision c4274eb9b196b00f2b0e673798d34696bf949154, 2026-12-12).

### milliseconds to require

Typical 8.13, interval 6.82 to 26.26, measure error 18.13, worst case 26.26 (revision c4274eb9b196b00f2b0e673798d34696bf949154, 2026-12-12).

### milliseconds to the first answer

Typical 18.579, interval 16.71 to 33.86, measure error 15.281, worst case 33.86 (revision c4274eb9b196b00f2b0e673798d34696bf949154, 2026-12-12).

## light

nothing extra to install

Measure: kilobytes the gem takes installed, with its runtime dependencies beside it. Compared against: `sys-cpu`, `facter` and `ohai`, each installed with everything it needs.

### KiB installed

Typical 112, interval 112 to 112, measure error 0, worst case 112 (revision 812ee6f77035992f203dd50e23f0665cd078a868, 2026-12-20).

### bytes the .gem is

Typical 36352, interval 36352 to 36352, measure error 0, worst case 36352 (revision 812ee6f77035992f203dd50e23f0665cd078a868, 2026-12-20).
