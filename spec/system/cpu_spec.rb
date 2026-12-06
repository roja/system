require 'spec_helper'

# The captured answers live in spec/fixtures/cpu: `proc_cpuinfo_linux.txt` is the first four processor blocks of a
# `/proc/cpuinfo` captured on a 48-core AMD EPYC Linux host, and `sysctl_hw_ncpu.txt` is what `sysctl -n hw.ncpu`
# printed on an 18-core macOS arm64 host.
RSpec.describe System::CPU do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'cpu', name).read
  end

  describe '.count' do
    # Callers put the answer in a numeric setting (a thread pool size, a ratio) without checking it, so it has to
    # be a positive Integer on every supported host rather than an exception or a guessed 1.
    it 'counts the CPUs as a positive Integer' do
      expect(described_class.count).to be_a(Integer).and be > 0
    end

    # Every fact `count` can consult, answered by the example rather than by the runner, so each platform path is
    # asserted on every operating system instead of assumed from the one the suite happens to run on.
    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = CpuFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # Ruby's own answer is a syscall with no child process, so it is the one the hot path takes.
      it 'prefers Etc.nprocessors to every other path' do
        present(:nprocessors => 8,
                :java_processors => 12,
                :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'),
                :sysctl => fixture('sysctl_hw_ncpu.txt'),
                :number_of_processors => '16')

        expect(described_class.count).to eq(8)
      end

      it 'counts the processor lines in /proc/cpuinfo on a host without a usable Etc' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'), :sysctl => fixture('sysctl_hw_ncpu.txt'))

        expect(described_class.count).to eq(4)
      end

      it 'counts what sysctl reports on a macOS host, which has no /proc/cpuinfo' do
        present(:sysctl => fixture('sysctl_hw_ncpu.txt'), :number_of_processors => '16')

        expect(described_class.count).to eq(18)
      end

      # Some Linux kernels describe the CPUs without a `processor` line (arm64 does), and the count then has to come
      # from somewhere else rather than from the zero lines the file holds.
      it 'moves on when /proc/cpuinfo holds no processor line' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux_no_processor_line.txt'),
                :sysctl => fixture('sysctl_hw_ncpu.txt'))

        expect(described_class.count).to eq(18)
      end

      # Windows has no sysctl, so the environment variable is the answer there and no child process is started.
      it 'counts NUMBER_OF_PROCESSORS on Windows, without asking for sysctl' do
        adapter = present(:unix => false, :number_of_processors => '16')

        expect(described_class.count).to eq(16)
        expect(adapter.asked).to_not include(:sysctl)
      end

      # JRuby's own count comes from the JVM, which knows the affinity mask it was started with.
      it 'counts the Java processors on JRuby, before reading /proc/cpuinfo' do
        present(:java_processors => 12, :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'), :sysctl => '18')

        expect(described_class.count).to eq(12)
      end

      # Ladder 2c: a count this host cannot determine is not a guessed 1, and the message says what was tried.
      it 'raises UnknownCount naming every path it tried when nothing answers' do
        present
        paths = ['Etc.nprocessors', 'Runtime.availableProcessors', '/proc/cpuinfo', 'sysctl -n hw.ncpu', 'NUMBER_OF_PROCESSORS']

        expect { described_class.count }.to raise_error(System::CPU::UnknownCount) do |error|
          expect(paths.reject { |path| error.message.include?(path) }).to be_empty
        end
      end

      # A core cannot appear or disappear under a running process, and the memo is what keeps the second call at the
      # latency the fast-path claim is measured against.
      it 'answers from the memo on the second call' do
        adapter = present(:nprocessors => 8)

        2.times { described_class.count }

        expect(adapter.asked).to eq([:nprocessors])
      end

      # A different adapter means a different host, which is what the fixture examples above rely on.
      it 'answers afresh once another adapter is presented' do
        present(:nprocessors => 8)
        expect(described_class.count).to eq(8)

        present(:nprocessors => 2)
        expect(described_class.count).to eq(2)
      end
    end
  end
end
