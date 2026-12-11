# TODO

What `system` does not do, and what would let each of these ship. The rule the 1.0.0 release set applies to everything
here: a part ships when the CI matrix can prove it on every platform the gem claims, because a feature nobody can test
is a claim nobody can check. A line without that condition is a wish, and does not belong in this file.

## Dropped in 1.0.0

These were promised by the README this library shipped with in 2010 and are not in 1.0.0. They are named here so the
next person does not reopen them by accident, and so the reason is on the record rather than in a commit message.

- **`GraphicsAdapter`, `Display` and `GPU`.** A headless runner has no display to read and no GPU to name, so a matrix
  cell cannot compare an answer with the platform's own tool. They come back if a runner with a display can be part of
  the matrix, where each answer is compared with what the platform reports.
- **The per-core CPU API.** `System::CPU.cores` shipped in 2.0.0: each core answers its index, and on Linux the package
  and physical core the kernel numbers it by and its live speed. Two parts are still out. `mhz` is `nil` on Windows,
  which states a per-core speed only through a performance counter rather than a property. And no core answers a
  cache, because all three platforms keep one per sharing group or per socket, so it belongs on a package object
  instead. `CPU[0].speed` and `CPU[0].cache` as 0.1.0 wrote them do not come back.
- **`OS.language` with `:iso_639` and its flags.** `System::Environment.language` shipped in 2.0.0, under the name of
  the thing the answer depends on: a language is a property of the environment a process was started in, not of the
  host, so the answer changes with a variable rather than with the machine. The table it needs is asserted one row per
  example, and the flags 0.1.0 wrote for the territory and the codeset do not come back, because those describe a
  locale rather than a language.
- **MRuby.** A default build has `ENV`, `File` and `IO.popen`, and no `RUBY_PLATFORM`, `RbConfig`, `Etc` or
  `Kernel#system`, `require` or `load`. So the obstacle is the loader rather than a C extension: nothing can be
  required into an mruby process, and the build would have to embed these files the way it embeds its own gems, with
  the platform string coming from the build rather than from an interpreter constant. It comes back with an mruby
  build that embeds the library and a matrix job that runs it, which is the only way to know the answers are right.

## Adapters

Every component that reads the platform through a command takes an adapter, so a captured reading can stand in for the
host and each platform path is tested on every runner: `CPU`, `Memory`, `Uptime`, `LoadAverage` and `Filesystem` do
this today. `OS` takes its platform strings as arguments, which is the same idea reached differently, and `Ruby` reads
`RbConfig`, which every interpreter the gem supports defines.

A component that grows a platform read which cannot be captured yet gets an adapter at that point, not before: an
adapter with nothing behind it is the stub this file exists to avoid.
