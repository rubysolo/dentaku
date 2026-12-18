require_relative "./literal"

module Dentaku
  module AST
    class String < Literal
      def quoted
        return "'#{ @value }'" if @value.include?('"') && !@value.include?("'")

        %Q{"#{ escaped }"}
      end

      def escaped
        @value.gsub('"', '\"')
      end
    end
  end
end
