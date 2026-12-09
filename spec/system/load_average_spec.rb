# frozen_string_literal: true

require 'spec_helper'

# The captured answers live in spec/fixtures/load_average: `proc_loadavg_linux.txt` is `/proc/loadavg` on this host and
# `sysctl_vm_loadavg.txt` is the shape `sysctl -n vm.loadavg` prints on macOS.
RSpec.describe System::LoadAverage do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'load_average', name).read
  end

  # A load average is only reported on a host that has one, and Windows does not.
  def skip_without_load_average
    skip 'Windows reports no load average' unless System::OS.unix?
  end

  describe 'the three averages' do
    it 'reports the 1, 5 and 15 minute averages as Floats' do
      skip_without_load_average

      expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
        .to all(be_a(Float).and(be >= 0.0))
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # /proc/loadavg carries the running and last process ids after the three averages, which are not part of them.
      it 'reads the three averages from /proc/loadavg and stops before the process counts' do
        present(:proc_loadavg => fixture('proc_loadavg_linux.txt'),
                :sysctl_loadavg => fixture('sysctl_vm_loadavg.txt'))

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([43.76, 45.21, 47.26])
      end

      # `sysctl -n vm.loadavg` prints the three inside braces, so the first token is punctuation rather than a number.
      it 'reads the three averages out of the braces sysctl prints on macOS' do
        present(:sysctl_loadavg => fixture('sysctl_vm_loadavg.txt'))

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([1.23, 1.45, 1.67])
      end

      # macOS localises what sysctl prints: under a German, French or other comma-decimal locale the table is
      # `{ 2,97 2,36 2,10 }`, and a decimal-point scan reads that as 2, 97 and 2.
      it 'reads a comma decimal point as a decimal point, not as a separator between numbers' do
        present(:sysctl_loadavg => fixture('sysctl_vm_loadavg_comma.txt'))

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([2.97, 2.36, 2.10])
      end

      # Two numbers are not three averages, and answering from them would put a wrong figure in front of a caller.
      it 'answers nil when the tool prints fewer than three numbers' do
        present(:sysctl_loadavg => fixture('sysctl_vm_loadavg_two_numbers.txt'))

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([nil, nil, nil])
      end

      # Neither is a table of four: the reading is not the shape this parses, so no figure is taken from it.
      it 'answers nil when the tool prints more than three numbers' do
        present(:sysctl_loadavg => fixture('sysctl_vm_loadavg_four_numbers.txt'))

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([nil, nil, nil])
      end

      # `/proc/loadavg` states the three averages in order and nothing else, so a token that is not a number at all
      # means the line is not a reading: the two numbers beside it would be handed back as the one- and fifteen-minute
      # averages from a table this parser did not understand.
      it 'answers nil when a token on the line is not a number' do
        present(:proc_loadavg => "1.23 n/a 1.67\n")

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([nil, nil, nil])
      end

      # A load average counts the threads ready to run, so a negative one is a reading the host cannot have produced,
      # and a figure below zero would reach a caller as a ratio or a chart.
      it 'answers nil when a token is below zero' do
        present(:proc_loadavg => "1.23 -0.42 1.67\n")

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([nil, nil, nil])
      end

      # The platform has no such figure, so every average answers nil rather than a zero a caller would chart as a
      # real reading, and nothing is run to look for one.
      it 'answers nil on Windows, which reports no load average' do
        adapter = present(:unix => false)

        expect([described_class.one_minute, described_class.five_minutes, described_class.fifteen_minutes])
          .to eq([nil, nil, nil])
        expect(adapter.asked).to be_empty
      end
    end
  end
end
