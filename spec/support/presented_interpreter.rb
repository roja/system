# frozen_string_literal: true

# An interpreter's name, and the language it was built in, are fixed when it is built, so the library reads each once a
# process and answers from memory after that. An example presents another interpreter by restating the constants the
# library read, which no process can do for itself, so what the example before it read has to be cleared first: without
# this every example after the first answers the first one's name.
#
# A fresh process is how a caller meets another interpreter, and that is what `spec/child/surface_child.rb` is for; this
# is only so a suite holding one process can ask about several.
RSpec.configure do |config|
  config.before do
    %i[@name @language].each do |variable|
      System::Ruby.remove_instance_variable(variable) if System::Ruby.instance_variable_defined?(variable)
    end
  end
end
