# frozen_string_literal: true

require 'spec_helper'

# The fixture examples pin what each path parses, on every runner. This one asks the platform's own tool for the same
# two answers, so a parser that drifts from the platform it describes is caught on that platform itself.
RSpec.describe 'the platform the suite runs on' do
  # The processors installed, which is the number /proc/cpuinfo and `Etc.nprocessors` both report. `nproc` without
  # `--all` answers the affinity mask the process was started with instead.
  def linux_count
    tool('nproc', '--all')
  end

  # The kernel's own count on the BSDs and on macOS.
  def unix_count
    tool('sysctl', '-n', 'hw.ncpu')
  end

  # The WMI answer Windows keeps for the number of logical processors, summed over sockets.
  def windows_count
    query = '(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum'

    tool('powershell', '-NoProfile', '-NonInteractive', '-Command', query)
  end

  def platform_count
    if System::OS.linux?
      linux_count
    elsif System::OS.unix?
      unix_count
    else
      windows_count
    end
  end

  def platform_name
    case uname
    when 'Linux' then [:linux]
    when 'Darwin' then %i[osx darwin]
    when /\A(Free|Open|Net)BSD\z/ then [:bsd]
    when 'SunOS' then [:solaris]
    else [ENV['OS'] == 'Windows_NT' ? :windows : :unknown]
    end
  end

  # The one tool every UNIX has, and the reason a Windows host has no answer here.
  def uname
    tool('uname', '-s')
  rescue SystemCallError
    nil
  end

  # Run a tool without a shell, and read only what it prints.
  def tool(*command)
    IO.popen(command, :err => File::NULL, &:read).to_s.strip
  end

  it 'reports the CPU count the platform reports' do
    expect(System::CPU.count).to eq(Integer(platform_count[/\d+/]))
  end

  it 'reports the operating system the platform reports' do
    expect(platform_name).to include(System::OS.name)
  end
end
