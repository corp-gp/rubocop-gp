# frozen_string_literal: true

module RuboCop
  module Cop
    module Gp
      # This cop checks for `||` / `&&` chains whose operands call methods on the
      # same receiver, and suggests evaluating the receiver once with `then`.
      #
      # Only receivers that are themselves a method call on something
      # (`a.b`, `@a.b`, `A.b(1)`) are checked: for a bare variable or a single
      # call (`a.x? || a.y?`) there is nothing to gain.
      #
      # The block parameter is `it` when the target Ruby version is 3.4 or newer,
      # and `_1` otherwise. With `_1` an offense inside a block that already uses
      # numbered parameters is not autocorrected, because nested numbered
      # parameters are a syntax error.
      #
      # The autocorrection is unsafe: the receiver is evaluated once instead of
      # once per operand, which changes behavior if it has side effects.
      #
      # @example
      #
      #   # bad
      #   feedback.communication_type.repeat_call_type? || feedback.communication_type.ozon_confirm?
      #
      #   # good
      #   feedback.communication_type.then { it.repeat_call_type? || it.ozon_confirm? }
      #
      #   # bad
      #   order.user.admin? && order.user.active? && order.user.confirmed?
      #
      #   # good
      #   order.user.then { it.admin? && it.active? && it.confirmed? }
      #
      #   # good - the receiver is a plain variable
      #   user.admin? || user.manager?
      #
      class RepeatedReceiver < Base
        extend AutoCorrector

        MSG = "Evaluate the repeated receiver `%<receiver>s` once with `then`."

        def on_or(node)
          check(node)
        end

        def on_and(node)
          check(node)
        end

        private

        def check(node)
          # Only the top of a chain: `a || b || c` is `(or (or a b) c)`.
          return if node.parent&.type == node.type

          operands = flatten(node, node.type)

          each_run(operands) do |run|
            register(run)
          end
        end

        def flatten(node, type)
          return [node] unless node.type == type

          node.children.flat_map { |child| flatten(child, type) }
        end

        # Yields every maximal run of two or more consecutive operands that share
        # a receiver. `||` and `&&` are associative, so a run in the middle of a
        # chain can be wrapped on its own.
        def each_run(operands)
          operands.chunk_while { |a, b| same_receiver?(a, b) }.each do |run|
            yield run if run.size > 1
          end
        end

        def same_receiver?(left, right)
          candidate?(left) && candidate?(right) && left.receiver == right.receiver
        end

        def candidate?(node)
          return false unless node.call_type?
          return false if !node.dot? && !node.safe_navigation?
          return false if node.arguments?

          receiver = node.receiver
          receiver&.call_type? && !receiver.receiver.nil?
        end

        def register(run)
          receiver = run.first.receiver
          range = run.first.source_range.join(run.last.source_range)

          add_offense(range, message: format(MSG, receiver: receiver.source)) do |corrector|
            next if param == "_1" && inside_numblock?(run.first)

            corrector.replace(range, correction(run, range, receiver))
          end
        end

        # Keeps the original text between the operands (operators, line breaks)
        # and only swaps each receiver for the block parameter.
        def correction(run, range, receiver)
          body = +""
          cursor = range.begin_pos

          run.each do |operand|
            receiver_range = operand.receiver.source_range
            body << source_between(cursor, receiver_range.begin_pos) << param
            cursor = receiver_range.end_pos
          end
          body << source_between(cursor, range.end_pos)

          "#{receiver.source}.then { #{body} }"
        end

        def source_between(begin_pos, end_pos)
          processed_source.buffer.source[begin_pos...end_pos]
        end

        def param
          target_ruby_version >= 3.4 ? "it" : "_1"
        end

        def inside_numblock?(node)
          node.each_ancestor(:numblock).any?
        end
      end
    end
  end
end
