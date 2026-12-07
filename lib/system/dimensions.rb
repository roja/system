# frozen_string_literal: true

require 'system/helpers/has_attributes'

class System
  # The dimensions for a display or shell size, as a value a caller builds.
  #
  # Nothing in this library produces one: it is here for a caller who needs a width and a height with the arithmetic a
  # value type gets, and it stays because 1.0.0 named it.
  #
  # @since 1.0.0
  class Dimensions
    include Helpers::HasAttributes

    # @param [#to_h] attributes
    # @since 1.0.0
    def initialize(attributes = {})
      @width = 0
      @height = 0

      update_attributes(attributes)
    end

    # @method width
    # Get the width in pixels.
    #
    # @return [Integer]
    # @since 1.0.0

    # @method width=
    # Set the width in pixels from anything answering `to_i`, and answer what it was set to.
    #
    # @since 1.0.0
    attribute(:width) { |value, _options| value.to_i }

    # @method height
    # Get the height in pixels.
    #
    # @return [Integer]
    # @since 1.0.0

    # @method height=
    # Set the height in pixels from anything answering `to_i`, and answer what it was set to.
    #
    # @since 1.0.0
    attribute(:height) { |value, _options| value.to_i }

    # Convert to a String.
    #
    # @return [String]
    # @since 1.0.0
    def to_s
      "#{@width}x#{@height}"
    end

    # Convert to an Array.
    #
    # @return [<Integer>]
    # @since 1.0.0
    def to_a
      [@width, @height]
    end

    # Convert to a Hash.
    #
    # @return [{ Symbol => Integer }]
    # @since 1.0.0
    def to_h
      { :width => @width, :height => @height }
    end
  end
end
