module Dentaku
  class DateArithmetic
    def initialize(date)
      if date.respond_to?(:strftime)
        @base = date
      else
        @base = Time.parse(date).to_datetime
      end
    rescue ::ArgumentError => e
      raise Dentaku::ArgumentError.for(:invalid_value, actual: date, expected: 'date or time'), e.message
    end

    def add(duration)
      case duration
      when Numeric
        @base + duration
      when Dentaku::AST::Duration::Value
        validate_duration(duration)
        case @base
        when Time
          change_datetime(@base.to_datetime, duration.unit, duration.value).to_time
        else
          change_datetime(@base, duration.unit, duration.value)
        end
      else
        raise Dentaku::ArgumentError.for(:incompatible_type, actual: duration, expected: Numeric),
          "'#{duration || duration.class}' is not coercible for date arithmetic"
      end
    rescue Dentaku::Error
      raise
    rescue ::TypeError => e
      raise Dentaku::ArgumentError.for(:incompatible_type, actual: duration, expected: @base.class), e.message
    rescue ::ArgumentError, ::RangeError => e
      raise Dentaku::ArgumentError.for(:invalid_value, actual: duration, expected: 'date or time'), e.message
    end

    def sub(duration)
      case duration
      when Date, DateTime, Numeric, Time
        @base - duration
      when Dentaku::AST::Duration::Value
        validate_duration(duration)
        case @base
        when Time
          change_datetime(@base.to_datetime, duration.unit, -duration.value).to_time
        else
          change_datetime(@base, duration.unit, -duration.value)
        end
      when Dentaku::TokenScanner::DATE_TIME_REGEXP
        @base - Time.parse(duration).to_datetime
      else
        raise Dentaku::ArgumentError.for(:incompatible_type, actual: duration, expected: Numeric),
          "'#{duration || duration.class}' is not coercible for date arithmetic"
      end
    rescue Dentaku::Error
      raise
    rescue ::TypeError => e
      raise Dentaku::ArgumentError.for(:incompatible_type, actual: duration, expected: @base.class), e.message
    rescue ::ArgumentError, ::RangeError => e
      raise Dentaku::ArgumentError.for(:invalid_value, actual: duration, expected: 'date or time'), e.message
    end

    private

    def validate_duration(duration)
      return if duration.value.is_a?(Numeric)

      raise Dentaku::ArgumentError.for(:incompatible_type, actual: duration.value, expected: Numeric),
        "DURATION() requires a numeric value"
    end

    def change_datetime(base, unit, value)
      case unit
      when :year
        base >> (value * 12)
      when :month
        base >> value
      when :day
        base + value
      end
    end
  end
end
